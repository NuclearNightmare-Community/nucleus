#include "CoreGenCommandlet.h"

#include "AssetRegistry/AssetRegistryModule.h"
#include "Blueprint/DragDropOperation.h"
#include "CommonButtonBase.h"
#include "CommonTextBlock.h"
#include "Blueprint/SlateBlueprintLibrary.h"
#include "Blueprint/UserWidget.h"
#include "Blueprint/WidgetBlueprintGeneratedClass.h"
#include "Blueprint/WidgetBlueprintLibrary.h"
#include "Blueprint/WidgetLayoutLibrary.h"
#include "Blueprint/WidgetTree.h"
#include "Components/BillboardComponent.h"
#include "Components/Border.h"
#include "Components/Button.h"
#include "Components/ButtonSlot.h"
#include "Components/CheckBox.h"
#include "Components/BorderSlot.h"
#include "Components/CanvasPanel.h"
#include "Components/CircularThrobber.h"
#include "Components/EditableText.h"
#include "Components/HorizontalBox.h"
#include "Components/HorizontalBoxSlot.h"
#include "Components/Image.h"
#include "Components/Overlay.h"
#include "Components/OverlaySlot.h"
#include "Components/ProgressBar.h"
#include "Components/ScrollBox.h"
#include "Components/SizeBox.h"
#include "Components/SizeBoxSlot.h"
#include "Components/SkeletalMeshComponent.h"
#include "Components/Slider.h"
#include "Components/Spacer.h"
#include "Components/StaticMeshComponent.h"
#include "Components/TextBlock.h"
#include "Components/VerticalBox.h"
#include "Components/VerticalBoxSlot.h"
#include "Components/Widget.h"
#include "EdGraphSchema_K2.h"
#include "Engine/Blueprint.h"
#include "Engine/BlueprintGeneratedClass.h"
#include "Engine/CollisionProfile.h"
#include "Engine/SCS_Node.h"
#include "Engine/SimpleConstructionScript.h"
#include "Engine/StaticMesh.h"
#include "Engine/Texture2D.h"
#include "Engine/UserDefinedEnum.h"
#include "ImageCore.h"
#include "ImageUtils.h"
#include "GameFramework/Actor.h"
#include "GameFramework/PlayerStart.h"
#include "InputCoreTypes.h"
#include "K2Node_BreakStruct.h"
#include "K2Node_CallFunction.h"
#include "K2Node_ComponentBoundEvent.h"
#include "K2Node_CustomEvent.h"
#include "K2Node_Event.h"
#include "K2Node_IfThenElse.h"
#include "K2Node_FunctionEntry.h"
#include "K2Node_FunctionResult.h"
#include "K2Node_MakeStruct.h"
#include "K2Node_Self.h"
#include "K2Node_VariableGet.h"
#include "K2Node_VariableSet.h"
#include "Kismet/KismetInputLibrary.h"
#include "Kismet/KismetMathLibrary.h"
#include "Kismet/KismetStringLibrary.h"
#include "Kismet/KismetTextLibrary.h"
#include "Kismet2/BlueprintEditorUtils.h"
#include "Kismet2/CompilerResultsLog.h"
#include "Kismet2/EnumEditorUtils.h"
#include "Kismet2/KismetEditorUtilities.h"
#include "Materials/MaterialInterface.h"
#include "Misc/FileHelper.h"
#include "Misc/PackageName.h"
#include "Misc/Paths.h"
#include "Sound/SlateSound.h"
#include "Sound/SoundBase.h"
#include "UObject/EnumProperty.h"
#include "UObject/SavePackage.h"
#include "WidgetBlueprint.h"

DEFINE_LOG_CATEGORY_STATIC(LogCoreGen, Log, All);

namespace
{
	const FName PN_Then = UEdGraphSchema_K2::PN_Then;
	const FName PN_Exec = UEdGraphSchema_K2::PN_Execute;
	const FName PN_Self = UEdGraphSchema_K2::PN_Self;
	const FName PN_Ret = UEdGraphSchema_K2::PN_ReturnValue;

	FEdGraphPinType PinType(FName Category, UObject* Sub = nullptr)
	{
		FEdGraphPinType T;
		T.PinCategory = Category;
		T.PinSubCategoryObject = Sub;
		return T;
	}
	FEdGraphPinType StrT() { return PinType(UEdGraphSchema_K2::PC_String); }
	/** A Blueprint "Float" (UE5: real, double precision); Lua numbers pass straight in. */
	FEdGraphPinType RealT()
	{
		FEdGraphPinType T = PinType(UEdGraphSchema_K2::PC_Real);
		T.PinSubCategory = UEdGraphSchema_K2::PC_Double;
		return T;
	}
	FEdGraphPinType Vec2T() { return PinType(UEdGraphSchema_K2::PC_Struct, TBaseStructure<FVector2D>::Get()); }
	FEdGraphPinType ObjT(UClass* C) { return PinType(UEdGraphSchema_K2::PC_Object, C); }
	FEdGraphPinType BoolT() { return PinType(UEdGraphSchema_K2::PC_Boolean); }
	FEdGraphPinType IntT() { return PinType(UEdGraphSchema_K2::PC_Int); }

	using FParams = TArray<TPair<FName, FEdGraphPinType>>;

	/** Places nodes left to right in one graph and wires them. Any missing pin is a generator bug, so it asserts. */
	struct FGraph
	{
		UBlueprint* BP;
		UEdGraph* G;
		const UEdGraphSchema_K2* K2 = GetDefault<UEdGraphSchema_K2>();
		int32 X = 0;

		FGraph(UBlueprint* InBP, UEdGraph* InG) : BP(InBP), G(InG) {}

		void Place(UEdGraphNode* N) { N->NodePosX = X; N->NodePosY = 0; X += 320; }

		/** A call to a function of the Blueprint itself (one added with AddFunction). */
		UK2Node_CallFunction* CallSelf(FName Fn)
		{
			FGraphNodeCreator<UK2Node_CallFunction> C(*G);
			UK2Node_CallFunction* N = C.CreateNode(false);
			N->FunctionReference.SetSelfMember(Fn);
			Place(N);
			C.Finalize();
			return N;
		}

		UK2Node_CallFunction* Call(UClass* Owner, FName Fn)
		{
			UFunction* F = Owner->FindFunctionByName(Fn);
			checkf(F, TEXT("No function %s on %s"), *Fn.ToString(), *Owner->GetName());
			FGraphNodeCreator<UK2Node_CallFunction> C(*G);
			UK2Node_CallFunction* N = C.CreateNode(false);
			N->SetFromFunction(F);
			Place(N);
			C.Finalize();
			return N;
		}

		UK2Node_VariableSet* Set(FName Var)
		{
			FGraphNodeCreator<UK2Node_VariableSet> C(*G);
			UK2Node_VariableSet* N = C.CreateNode(false);
			N->VariableReference.SetSelfMember(Var);
			Place(N);
			C.Finalize();
			return N;
		}

		/**
		 * A custom event; NetFlags (FUNC_Net | ...) make it an RPC. One string input named Param. Ported from the network
		 * spike's FGraph::Custom (mods/net-spike, NetSpikeGenCommandlet.cpp), with the pin name as a parameter.
		 */
		UK2Node_CustomEvent* Custom(FName Name, uint32 NetFlags, FName Param)
		{
			FGraphNodeCreator<UK2Node_CustomEvent> C(*G);
			UK2Node_CustomEvent* N = C.CreateNode(false);
			N->CustomFunctionName = Name;
			N->FunctionFlags |= NetFlags;
			Place(N);
			C.Finalize();
			N->CreateUserDefinedPin(Param, StrT(), EGPD_Output, false);
			return N;
		}

		/** A Branch node: Condition in, then / else out. */
		UK2Node_IfThenElse* Branch()
		{
			FGraphNodeCreator<UK2Node_IfThenElse> C(*G);
			UK2Node_IfThenElse* N = C.CreateNode(false);
			Place(N);
			C.Finalize();
			return N;
		}

		UK2Node_VariableGet* Get(FName Var)
		{
			FGraphNodeCreator<UK2Node_VariableGet> C(*G);
			UK2Node_VariableGet* N = C.CreateNode(false);
			N->VariableReference.SetSelfMember(Var);
			Place(N);
			C.Finalize();
			return N;
		}

		/** A Make <Struct> node; its input pins are named after the struct's members. */
		UK2Node_MakeStruct* MakeStruct(UScriptStruct* Struct)
		{
			FGraphNodeCreator<UK2Node_MakeStruct> C(*G);
			UK2Node_MakeStruct* N = C.CreateNode(false);
			N->StructType = Struct;
			Place(N);
			C.Finalize();
			return N;
		}

		/** The node's one data output pin (a Make <Struct> node names it after the struct). */
		UEdGraphPin* OnlyOutput(UEdGraphNode* N)
		{
			UEdGraphPin* Found = nullptr;
			for (UEdGraphPin* P : N->Pins)
			{
				if (P->Direction == EGPD_Output && P->PinType.PinCategory != UEdGraphSchema_K2::PC_Exec)
				{
					checkf(!Found, TEXT("More than one output pin on %s"), *N->GetNodeTitle(ENodeTitleType::ListView).ToString());
					Found = P;
				}
			}
			checkf(Found, TEXT("No output pin on %s"), *N->GetNodeTitle(ENodeTitleType::ListView).ToString());
			return Found;
		}

		UEdGraphPin* Pin(UEdGraphNode* N, FName Name)
		{
			UEdGraphPin* P = N->FindPin(Name);
			checkf(P, TEXT("No pin %s on %s"), *Name.ToString(), *N->GetNodeTitle(ENodeTitleType::ListView).ToString());
			return P;
		}

		void Link(UEdGraphPin* A, UEdGraphPin* B)
		{
			const bool bOk = K2->TryCreateConnection(A, B);
			checkf(bOk, TEXT("Cannot connect %s -> %s"), *A->GetName(), *B->GetName());
		}
		void Link(UEdGraphNode* A, FName APin, UEdGraphNode* B, FName BPin) { Link(Pin(A, APin), Pin(B, BPin)); }

		/** Wires the exec pins of the given nodes in order, skipping pure nodes. */
		void Chain(std::initializer_list<UEdGraphNode*> Nodes)
		{
			UEdGraphNode* Prev = nullptr;
			for (UEdGraphNode* N : Nodes)
			{
				const bool bHasIn = N->FindPin(PN_Exec) != nullptr;
				const bool bHasOut = N->FindPin(PN_Then) != nullptr;
				if (!bHasIn && !bHasOut)
				{
					continue;
				}
				if (Prev && bHasIn)
				{
					Link(Prev, PN_Then, N, PN_Exec);
				}
				Prev = bHasOut ? N : nullptr;
			}
		}

		void Default(UEdGraphNode* N, FName PinName, const FString& Value) { K2->TrySetDefaultValue(*Pin(N, PinName), Value); }
	};

	struct FFunc
	{
		UEdGraph* G = nullptr;
		UK2Node_FunctionEntry* Entry = nullptr;
		UK2Node_FunctionResult* Result = nullptr;
	};

	FFunc AddFunction(UBlueprint* BP, FName Name, const FParams& In, const FParams& Out)
	{
		FFunc F;
		F.G = FBlueprintEditorUtils::CreateNewGraph(BP, Name, UEdGraph::StaticClass(), UEdGraphSchema_K2::StaticClass());
		FBlueprintEditorUtils::AddFunctionGraph<UClass>(BP, F.G, /*bIsUserCreated*/ true, static_cast<UClass*>(nullptr));
		TArray<UK2Node_FunctionEntry*> Entries;
		F.G->GetNodesOfClass(Entries);
		check(Entries.Num() == 1);
		F.Entry = Entries[0];
		for (const auto& P : In)
		{
			F.Entry->CreateUserDefinedPin(P.Key, P.Value, EGPD_Output, false);
		}
		if (Out.Num() > 0)
		{
			FGraphNodeCreator<UK2Node_FunctionResult> C(*F.G);
			F.Result = C.CreateNode(false);
			F.Result->FunctionReference = F.Entry->FunctionReference;
			F.Result->NodePosX = 1600;
			C.Finalize();
			for (const auto& P : Out)
			{
				F.Result->CreateUserDefinedPin(P.Key, P.Value, EGPD_Input, false);
			}
		}
		return F;
	}

	void ClearGraph(UBlueprint* BP, UEdGraph* G)
	{
		// New Blueprints come with disabled placeholder events (BeginPlay, Tick...); start from an empty graph.
		for (UEdGraphNode* N : TArray<UEdGraphNode*>(G->Nodes))
		{
			FBlueprintEditorUtils::RemoveNode(BP, N, /*bDontRecompile*/ true);
		}
	}

	bool Compile(UBlueprint* BP)
	{
		FCompilerResultsLog Results;
		FKismetEditorUtilities::CompileBlueprint(BP, EBlueprintCompileOptions::SkipGarbageCollection, &Results);
		for (const TSharedRef<FTokenizedMessage>& M : Results.Messages)
		{
			UE_LOG(LogCoreGen, Display, TEXT("  [%s] %s"), *BP->GetName(), *M->ToText().ToString());
		}
		if (BP->Status == BS_Error || Results.NumErrors > 0)
		{
			UE_LOG(LogCoreGen, Error, TEXT("%s failed to compile (%d errors)"), *BP->GetPathName(), Results.NumErrors);
			return false;
		}
		return true;
	}

	bool Save(UObject* BP)
	{
		UPackage* Pkg = BP->GetOutermost();
		FAssetRegistryModule::AssetCreated(BP);
		Pkg->MarkPackageDirty();
		const FString File = FPackageName::LongPackageNameToFilename(Pkg->GetName(), FPackageName::GetAssetPackageExtension());
		FSavePackageArgs Args;
		Args.TopLevelFlags = RF_Public | RF_Standalone;
		const bool bOk = UPackage::SavePackage(Pkg, BP, *File, Args);
		UE_LOG(LogCoreGen, Display, TEXT("%s %s -> %s"), bOk ? TEXT("Saved") : TEXT("FAILED to save"), *Pkg->GetName(), *File);
		return bOk;
	}

	UBlueprint* NewBlueprint(const FString& LongName, UClass* Parent, TSubclassOf<UBlueprint> BPClass, TSubclassOf<UBlueprintGeneratedClass> GenClass)
	{
		UPackage* Pkg = CreatePackage(*LongName);
		Pkg->FullyLoad();
		return FKismetEditorUtilities::CreateBlueprint(Parent, Pkg, FName(FPackageName::GetShortName(LongName)), BPTYPE_Normal, BPClass, GenClass, TEXT("CoreGen"));
	}

	// ---------------------------------------------------------------- story 2 (Mod Manager v1): the game look's setters
	// Lua passes only objects (a font, a material, loaded by path at runtime: nothing of the game's is cooked in) and
	// numbers; the structs are made here.

	FEdGraphPinType LinearColorT() { return PinType(UEdGraphSchema_K2::PC_Struct, TBaseStructure<FLinearColor>::Get()); }
	const TCHAR* WhiteColor = TEXT("(R=1.000000,G=1.000000,B=1.000000,A=1.000000)");

	/** MakeColor(R, G, B, A) fed from four entry pins (names Prefix + R/G/B/A); returns the node. */
	UK2Node_CallFunction* ColorFrom(FGraph& G, UEdGraphNode* Entry, const FString& Prefix)
	{
		UK2Node_CallFunction* Make = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, MakeColor));
		for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")})
		{
			G.Link(Entry, FName(Prefix + Ch), Make, FName(Ch));
		}
		return Make;
	}
	/** MakeColor(R, G, B) constants and A from one entry pin. */
	UK2Node_CallFunction* ColorAlphaFrom(FGraph& G, UEdGraphNode* Entry, FName APin, const TCHAR* R, const TCHAR* Gr, const TCHAR* B)
	{
		UK2Node_CallFunction* Make = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, MakeColor));
		G.Default(Make, TEXT("R"), R);
		G.Default(Make, TEXT("G"), Gr);
		G.Default(Make, TEXT("B"), B);
		G.Link(Entry, APin, Make, TEXT("A"));
		return Make;
	}
	/** A Make SlateColor whose SpecifiedColor is the given colour pin; returns its output pin. */
	UEdGraphPin* SlateColorOf(FGraph& G, UEdGraphPin* LinearColor)
	{
		UK2Node_MakeStruct* Color = G.MakeStruct(FSlateColor::StaticStruct());
		G.Link(LinearColor, G.Pin(Color, FName(TEXT("SpecifiedColor"))));
		return G.OnlyOutput(Color);
	}
	/** A Make SlateFontInfo with FontObject and Size from two pins (every other member at its default); its output pin. */
	UEdGraphPin* FontInfoOf(FGraph& G, UEdGraphPin* Font, UEdGraphPin* Size)
	{
		UK2Node_MakeStruct* Info = G.MakeStruct(FSlateFontInfo::StaticStruct());
		G.Link(Font, G.Pin(Info, GET_MEMBER_NAME_CHECKED(FSlateFontInfo, FontObject)));
		G.Link(Size, G.Pin(Info, GET_MEMBER_NAME_CHECKED(FSlateFontInfo, Size)));
		return G.OnlyOutput(Info);
	}
	/** UWidgetBlueprintLibrary::MakeBrushFromMaterial(Material pin, 32, 32); its output pin. */
	UEdGraphPin* MaterialBrushOf(FGraph& G, UEdGraphPin* Material)
	{
		UK2Node_CallFunction* Make = G.Call(UWidgetBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidgetBlueprintLibrary, MakeBrushFromMaterial));
		G.Link(Material, G.Pin(Make, TEXT("Material")));
		return G.Pin(Make, PN_Ret);
	}

	// ---------------------------------------------------------------- UI design system story 2: brushes from pins

	/** MakeVector2D(X pin, Y pin); its output pin (a brush's ImageSize takes it through Blueprint's Vector2D conversion). */
	UEdGraphPin* Vec2Of(FGraph& G, UEdGraphPin* X, UEdGraphPin* Y)
	{
		UK2Node_CallFunction* Make = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, MakeVector2D));
		G.Link(X, G.Pin(Make, TEXT("X")));
		G.Link(Y, G.Pin(Make, TEXT("Y")));
		return G.Pin(Make, PN_Ret);
	}
	/** A Make Margin from four pins (one pin may be given for several sides); its output pin. */
	UEdGraphPin* MarginOf(FGraph& G, UEdGraphPin* L, UEdGraphPin* T, UEdGraphPin* R, UEdGraphPin* B)
	{
		UK2Node_MakeStruct* M = G.MakeStruct(FMargin::StaticStruct());
		G.Link(L, G.Pin(M, GET_MEMBER_NAME_CHECKED(FMargin, Left)));
		G.Link(T, G.Pin(M, GET_MEMBER_NAME_CHECKED(FMargin, Top)));
		G.Link(R, G.Pin(M, GET_MEMBER_NAME_CHECKED(FMargin, Right)));
		G.Link(B, G.Pin(M, GET_MEMBER_NAME_CHECKED(FMargin, Bottom)));
		return G.OnlyOutput(M);
	}
	/** MakeColor with constant channels; the node. */
	UK2Node_CallFunction* ConstColor(FGraph& G, float R, float Gr, float B, float A)
	{
		UK2Node_CallFunction* Make = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, MakeColor));
		G.Default(Make, TEXT("R"), FString::SanitizeFloat(R));
		G.Default(Make, TEXT("G"), FString::SanitizeFloat(Gr));
		G.Default(Make, TEXT("B"), FString::SanitizeFloat(B));
		G.Default(Make, TEXT("A"), FString::SanitizeFloat(A));
		return Make;
	}
	/**
	 * A Make SlateBrush: the members in Links (member -> pin) linked, the ones in Defaults (member -> default text, such
	 * as DrawAs "Box") set, every other member at FSlateBrush's default. Its output pin.
	 */
	UEdGraphPin* BrushOf(FGraph& G, const TArray<TPair<FName, UEdGraphPin*>>& Links, const TArray<TPair<FName, FString>>& Defaults)
	{
		UK2Node_MakeStruct* B = G.MakeStruct(FSlateBrush::StaticStruct());
		for (const TPair<FName, UEdGraphPin*>& L : Links) G.Link(L.Value, G.Pin(B, L.Key));
		for (const TPair<FName, FString>& D : Defaults) G.Default(B, D.Key, D.Value);
		return G.OnlyOutput(B);
	}
	/**
	 * The game's 9-slice brush (docs/game-ui-components.md 3.3, 3.13): Resource drawn as a Box of ImageSize (SizeX,
	 * SizeY) with the same UV Margin on every side, tint white (the caller's brush colour tints it). Its output pin.
	 */
	UEdGraphPin* BoxBrushOf(FGraph& G, UEdGraphPin* Resource, UEdGraphPin* SizeX, UEdGraphPin* SizeY, UEdGraphPin* Margin)
	{
		return BrushOf(G, {{FName(TEXT("ResourceObject")), Resource},
			{GET_MEMBER_NAME_CHECKED(FSlateBrush, ImageSize), Vec2Of(G, SizeX, SizeY)},
			{GET_MEMBER_NAME_CHECKED(FSlateBrush, Margin), MarginOf(G, Margin, Margin, Margin, Margin)}},
			{{GET_MEMBER_NAME_CHECKED(FSlateBrush, DrawAs), TEXT("Box")}});
	}
	/** A Make SlateSound whose resource is the Sound pin (None: no sound); its output pin. */
	UEdGraphPin* SoundOf(FGraph& G, UEdGraphPin* Sound)
	{
		UK2Node_MakeStruct* S = G.MakeStruct(FSlateSound::StaticStruct());
		G.Link(Sound, G.Pin(S, TEXT("ResourceObject")));
		return G.OnlyOutput(S);
	}

	/**
	 * SetBackgroundMaterial(Material: MaterialInterface, R, G, B, A, Padding: Float) and SetBackgroundSolid() on a widget
	 * with a Border "Background": the material brush tinted by the Border's brush colour, with the same padding all
	 * round; Solid puts back the default brush (a solid quad, the Border's starting brush) for a plain style.
	 * UI design system story 2 (G3): SetBackgroundBox(Material, R, G, B, A, Padding, SizeX, SizeY, Margin: Float), the
	 * same with the material drawn as the game draws it: a Box of SizeX x SizeY with Margin on every side (9-slice).
	 */
	struct FMaterialFns { FFunc Mat; FFunc Solid; FFunc Box; };
	FMaterialFns AddBackgroundMaterial(UBlueprint* BP)
	{
		FMaterialFns F;
		F.Mat = AddFunction(BP, TEXT("SetBackgroundMaterial"), {{TEXT("Material"), ObjT(UMaterialInterface::StaticClass())},
			{TEXT("R"), RealT()}, {TEXT("G"), RealT()}, {TEXT("B"), RealT()}, {TEXT("A"), RealT()}, {TEXT("Padding"), RealT()}}, {});
		F.Solid = AddFunction(BP, TEXT("SetBackgroundSolid"), {}, {});
		F.Box = AddFunction(BP, TEXT("SetBackgroundBox"), {{TEXT("Material"), ObjT(UMaterialInterface::StaticClass())},
			{TEXT("R"), RealT()}, {TEXT("G"), RealT()}, {TEXT("B"), RealT()}, {TEXT("A"), RealT()}, {TEXT("Padding"), RealT()},
			{TEXT("SizeX"), RealT()}, {TEXT("SizeY"), RealT()}, {TEXT("Margin"), RealT()}}, {});
		return F;
	}
	void FillBackgroundMaterial(UBlueprint* BP, const FMaterialFns& F)
	{
		for (const bool bBox : {false, true})
		{
			const FFunc& Fn = bBox ? F.Box : F.Mat;
			FGraph G(BP, Fn.G);
			UK2Node_VariableGet* GetBg = G.Get(TEXT("Background"));
			UEdGraphPin* Brush = bBox
				? BoxBrushOf(G, G.Pin(Fn.Entry, TEXT("Material")), G.Pin(Fn.Entry, TEXT("SizeX")), G.Pin(Fn.Entry, TEXT("SizeY")), G.Pin(Fn.Entry, TEXT("Margin")))
				: MaterialBrushOf(G, G.Pin(Fn.Entry, TEXT("Material")));
			UK2Node_CallFunction* SetBrush = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetBrush));
			G.Link(GetBg, TEXT("Background"), SetBrush, PN_Self);
			G.Link(Brush, G.Pin(SetBrush, TEXT("InBrush")));
			UK2Node_CallFunction* Make = ColorFrom(G, Fn.Entry, TEXT(""));
			UK2Node_CallFunction* SetColor = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetBrushColor));
			G.Link(GetBg, TEXT("Background"), SetColor, PN_Self);
			G.Link(Make, PN_Ret, SetColor, TEXT("InBrushColor"));
			UK2Node_MakeStruct* Margin = G.MakeStruct(FMargin::StaticStruct());
			for (const FName Side : {GET_MEMBER_NAME_CHECKED(FMargin, Left), GET_MEMBER_NAME_CHECKED(FMargin, Top),
			                         GET_MEMBER_NAME_CHECKED(FMargin, Right), GET_MEMBER_NAME_CHECKED(FMargin, Bottom)})
			{
				G.Link(Fn.Entry, TEXT("Padding"), Margin, Side);
			}
			UK2Node_CallFunction* SetPad = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetPadding));
			G.Link(GetBg, TEXT("Background"), SetPad, PN_Self);
			G.Link(G.OnlyOutput(Margin), G.Pin(SetPad, TEXT("InPadding")));
			G.Chain({Fn.Entry, SetBrush, SetColor, SetPad});
		}
		{
			FGraph G(BP, F.Solid.G);
			UK2Node_VariableGet* GetBg = G.Get(TEXT("Background"));
			UK2Node_MakeStruct* Brush = G.MakeStruct(FSlateBrush::StaticStruct());
			UK2Node_CallFunction* SetBrush = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetBrush));
			G.Link(GetBg, TEXT("Background"), SetBrush, PN_Self);
			G.Link(G.OnlyOutput(Brush), G.Pin(SetBrush, TEXT("InBrush")));
			G.Chain({F.Solid.Entry, SetBrush});
		}
	}

	/** A Border "Background" (alpha 0, padding 0, self-hit-test-invisible) as the root of a widget tree; returns it. */
	UBorder* RootBackground(UWidgetTree* T)
	{
		UBorder* Background = T->ConstructWidget<UBorder>(UBorder::StaticClass(), TEXT("Background"));
		Background->SetBrushColor(FLinearColor(0.f, 0.f, 0.f, 0.f));
		Background->SetPadding(FMargin(0.f));
		Background->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Background->bIsVariable = true;
		return Background;
	}

	/**
	 * WBP_<Core>Text: Border "Background" -> TextBlock "Text" (white, drop shadow, size 18), and three functions:
	 *   SetText(NewText: String)                  Text.SetText(NewText)
	 *   SetBackground(R, G, B, A: Float)          Background.SetBrushColor((R, G, B, A)); A = 0 shows no box
	 *   SetBackgroundPadding(Padding: Float)      Background.SetPadding(Padding on all four sides)
	 * Story 2 (Mod Manager v1, the game look; Lua passes objects loaded by path and numbers):
	 *   SetFontObject(Font: Object, Size: Float)             Text.SetFont(FontInfo(Font, Size))
	 *   SetTextColor(R, G, B, A, ShadowA: Float)             text colour (R, G, B, A), shadow colour (0, 0, 0, ShadowA)
	 *   SetBackgroundMaterial(Material, R, G, B, A, Padding) Background brush from the material, its tint, padding
	 *   SetBackgroundSolid()                                 Background brush back to the default solid quad
	 * The Border is hit-test invisible and starts at alpha 0 with padding 0, so an unstyled element looks and measures
	 * exactly like the bare TextBlock it replaces. Lua creates it, parents it into a game canvas and calls these; it
	 * carries no logic of its own.
	 *
	 * Story 8 names the padding function SetPadding. UUserWidget already has a native SetPadding(FMargin) (padding
	 * outside the root widget), so a Blueprint function of that name would collide with it; it is SetBackgroundPadding.
	 */
	UWidgetBlueprint* BuildText(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sText"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		for (const TCHAR* Fn : {TEXT("SetText"), TEXT("SetBackground"), TEXT("SetBackgroundPadding"), TEXT("SetFontObject"),
		                        TEXT("SetTextColor"), TEXT("SetBackgroundMaterial"), TEXT("SetBackgroundSolid"), TEXT("SetBackgroundBox")})
		{
			// A name the parent class already has would shadow or clash with it: fail loudly here, not in game.
			checkf(!UUserWidget::StaticClass()->FindFunctionByName(Fn), TEXT("UUserWidget already has a function %s"), Fn);
		}

		UWidgetTree* T = WBP->WidgetTree;
		UBorder* Background = T->ConstructWidget<UBorder>(UBorder::StaticClass(), TEXT("Background"));
		Background->SetBrushColor(FLinearColor(0.f, 0.f, 0.f, 0.f));
		Background->SetPadding(FMargin(0.f));
		Background->SetVisibility(ESlateVisibility::HitTestInvisible);
		Background->bIsVariable = true;
		T->RootWidget = Background;

		UTextBlock* Text = T->ConstructWidget<UTextBlock>(UTextBlock::StaticClass(), TEXT("Text"));
		Text->SetText(FText::GetEmpty());
		Text->SetColorAndOpacity(FSlateColor(FLinearColor::White));
		Text->SetShadowOffset(FVector2D(1.f, 1.f));
		Text->SetShadowColorAndOpacity(FLinearColor(0.f, 0.f, 0.f, 0.85f));
		FSlateFontInfo Font = Text->GetFont();
		Font.Size = 18;
		Text->SetFont(Font);
		Text->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Text->bIsVariable = true;
		UBorderSlot* TextSlot = CastChecked<UBorderSlot>(Background->AddChild(Text));
		TextSlot->SetPadding(FMargin(0.f));
		TextSlot->SetHorizontalAlignment(HAlign_Fill);
		TextSlot->SetVerticalAlignment(VAlign_Fill);
		WBP->OnVariableAdded(TEXT("Background"));
		WBP->OnVariableAdded(TEXT("Text"));

		// The functions need the compiled widget variables, so compile first.
		FFunc SetText = AddFunction(WBP, TEXT("SetText"), {{TEXT("NewText"), StrT()}}, {});
		FFunc SetBg = AddFunction(WBP, TEXT("SetBackground"),
			{{TEXT("R"), RealT()}, {TEXT("G"), RealT()}, {TEXT("B"), RealT()}, {TEXT("A"), RealT()}}, {});
		FFunc SetPad = AddFunction(WBP, TEXT("SetBackgroundPadding"), {{TEXT("Padding"), RealT()}}, {});
		FFunc SetFontObj = AddFunction(WBP, TEXT("SetFontObject"), {{TEXT("Font"), ObjT(UObject::StaticClass())}, {TEXT("Size"), RealT()}}, {});
		FFunc SetColor = AddFunction(WBP, TEXT("SetTextColor"),
			{{TEXT("R"), RealT()}, {TEXT("G"), RealT()}, {TEXT("B"), RealT()}, {TEXT("A"), RealT()}, {TEXT("ShadowA"), RealT()}}, {});
		FMaterialFns Mat = AddBackgroundMaterial(WBP);
		if (!Compile(WBP)) return nullptr;
		FillBackgroundMaterial(WBP, Mat);
		{
			// SetFontObject(Font, Size): Text.SetFont(FontInfo(Font, Size)).
			FGraph G(WBP, SetFontObj.G);
			UK2Node_VariableGet* GetText = G.Get(TEXT("Text"));
			UEdGraphPin* Info = FontInfoOf(G, G.Pin(SetFontObj.Entry, TEXT("Font")), G.Pin(SetFontObj.Entry, TEXT("Size")));
			UK2Node_CallFunction* Set = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetFont));
			G.Link(GetText, TEXT("Text"), Set, PN_Self);
			G.Link(Info, G.Pin(Set, TEXT("InFontInfo")));
			G.Chain({SetFontObj.Entry, Set});
		}
		{
			// SetTextColor(R, G, B, A, ShadowA): Text colour, then shadow colour (0, 0, 0, ShadowA).
			FGraph G(WBP, SetColor.G);
			UK2Node_VariableGet* GetText = G.Get(TEXT("Text"));
			UK2Node_CallFunction* Make = ColorFrom(G, SetColor.Entry, TEXT(""));
			UK2Node_CallFunction* SetC = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetColorAndOpacity));
			G.Link(GetText, TEXT("Text"), SetC, PN_Self);
			G.Link(SlateColorOf(G, G.Pin(Make, PN_Ret)), G.Pin(SetC, TEXT("InColorAndOpacity")));
			UK2Node_CallFunction* Shadow = ColorAlphaFrom(G, SetColor.Entry, TEXT("ShadowA"), TEXT("0.0"), TEXT("0.0"), TEXT("0.0"));
			UK2Node_CallFunction* SetS = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetShadowColorAndOpacity));
			G.Link(GetText, TEXT("Text"), SetS, PN_Self);
			G.Link(Shadow, PN_Ret, SetS, TEXT("InShadowColorAndOpacity"));
			G.Chain({SetColor.Entry, SetC, SetS});
		}
		{
			// SetBackground(R, G, B, A): Background.SetBrushColor(MakeColor(R, G, B, A)).
			FGraph G(WBP, SetBg.G);
			UK2Node_VariableGet* GetBg = G.Get(TEXT("Background"));
			UK2Node_CallFunction* Make = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, MakeColor));
			G.Link(SetBg.Entry, TEXT("R"), Make, TEXT("R"));
			G.Link(SetBg.Entry, TEXT("G"), Make, TEXT("G"));
			G.Link(SetBg.Entry, TEXT("B"), Make, TEXT("B"));
			G.Link(SetBg.Entry, TEXT("A"), Make, TEXT("A"));
			UK2Node_CallFunction* Set = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetBrushColor));
			G.Link(GetBg, TEXT("Background"), Set, PN_Self);
			G.Link(Make, PN_Ret, Set, TEXT("InBrushColor"));
			G.Chain({SetBg.Entry, Set});
		}
		{
			// SetBackgroundPadding(Padding): Background.SetPadding(Margin(Padding, Padding, Padding, Padding)).
			FGraph G(WBP, SetPad.G);
			UK2Node_VariableGet* GetBg = G.Get(TEXT("Background"));
			UK2Node_MakeStruct* Margin = G.MakeStruct(FMargin::StaticStruct());
			for (const FName Side : {GET_MEMBER_NAME_CHECKED(FMargin, Left), GET_MEMBER_NAME_CHECKED(FMargin, Top),
			                         GET_MEMBER_NAME_CHECKED(FMargin, Right), GET_MEMBER_NAME_CHECKED(FMargin, Bottom)})
			{
				G.Link(SetPad.Entry, TEXT("Padding"), Margin, Side);
			}
			UK2Node_CallFunction* Set = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetPadding));
			G.Link(GetBg, TEXT("Background"), Set, PN_Self);
			G.Link(G.OnlyOutput(Margin), G.Pin(Set, TEXT("InPadding")));
			G.Chain({SetPad.Entry, Set});
		}
		{
			FGraph G(WBP, SetText.G);
			UK2Node_VariableGet* GetText = G.Get(TEXT("Text"));
			UK2Node_CallFunction* ToText = G.Call(UKismetTextLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetTextLibrary, Conv_StringToText));
			G.Link(SetText.Entry, TEXT("NewText"), ToText, TEXT("InString"));
			UK2Node_CallFunction* Set = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetText));
			G.Link(GetText, TEXT("Text"), Set, PN_Self);
			G.Link(ToText, PN_Ret, Set, TEXT("InText"));
			G.Chain({SetText.Entry, Set});
		}

		if (!Compile(WBP) || !Save(WBP)) return nullptr;
		return WBP;
	}

	/** Fails loudly when a function name would clash with one UUserWidget already has (shadowing it in game). */
	void CheckNames(std::initializer_list<const TCHAR*> Names)
	{
		for (const TCHAR* Fn : Names)
		{
			checkf(!UUserWidget::StaticClass()->FindFunctionByName(Fn), TEXT("UUserWidget already has a function %s"), Fn);
		}
	}

	/** The panel's and the button's SetBackground(R, G, B, A) and SetBackgroundPadding(Padding), as on the text widget. */
	FFunc AddSetBackground(UBlueprint* BP)
	{
		return AddFunction(BP, TEXT("SetBackground"), {{TEXT("R"), RealT()}, {TEXT("G"), RealT()}, {TEXT("B"), RealT()}, {TEXT("A"), RealT()}}, {});
	}
	void FillBackground(UWidgetBlueprint* WBP, const FFunc& SetBg, const FFunc& SetPad)
	{
		{
			FGraph G(WBP, SetBg.G);
			UK2Node_VariableGet* GetBg = G.Get(TEXT("Background"));
			UK2Node_CallFunction* Make = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, MakeColor));
			G.Link(SetBg.Entry, TEXT("R"), Make, TEXT("R"));
			G.Link(SetBg.Entry, TEXT("G"), Make, TEXT("G"));
			G.Link(SetBg.Entry, TEXT("B"), Make, TEXT("B"));
			G.Link(SetBg.Entry, TEXT("A"), Make, TEXT("A"));
			UK2Node_CallFunction* Set = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetBrushColor));
			G.Link(GetBg, TEXT("Background"), Set, PN_Self);
			G.Link(Make, PN_Ret, Set, TEXT("InBrushColor"));
			G.Chain({SetBg.Entry, Set});
		}
		{
			FGraph G(WBP, SetPad.G);
			UK2Node_VariableGet* GetBg = G.Get(TEXT("Background"));
			UK2Node_MakeStruct* Margin = G.MakeStruct(FMargin::StaticStruct());
			for (const FName Side : {GET_MEMBER_NAME_CHECKED(FMargin, Left), GET_MEMBER_NAME_CHECKED(FMargin, Top),
			                         GET_MEMBER_NAME_CHECKED(FMargin, Right), GET_MEMBER_NAME_CHECKED(FMargin, Bottom)})
			{
				G.Link(SetPad.Entry, TEXT("Padding"), Margin, Side);
			}
			UK2Node_CallFunction* Set = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetPadding));
			G.Link(GetBg, TEXT("Background"), Set, PN_Self);
			G.Link(G.OnlyOutput(Margin), G.Pin(Set, TEXT("InPadding")));
			G.Chain({SetPad.Entry, Set});
		}
	}

	/**
	 * The tag of a panel or a button (stories 14-15): a String variable CoreTag, set by SetTag(NewTag). Not ToolTipText as
	 * on the text widget: a tooltip on a hit-testable widget (a button, or a panel holding one) would show on hover.
	 */
	FFunc AddTag(UBlueprint* BP)
	{
		FBlueprintEditorUtils::AddMemberVariable(BP, TEXT("CoreTag"), StrT(), TEXT(""));
		return AddFunction(BP, TEXT("SetTag"), {{TEXT("NewTag"), StrT()}}, {});
	}
	void FillTag(UBlueprint* BP, const FFunc& SetTag)
	{
		FGraph G(BP, SetTag.G);
		UK2Node_VariableSet* Set = G.Set(TEXT("CoreTag"));
		G.Link(SetTag.Entry, TEXT("NewTag"), Set, TEXT("CoreTag"));
		G.Chain({SetTag.Entry, Set});
	}


	/**
	 * WBP_<Core>Panel (story 14): Border "Background" -> Overlay "Layers" -> [VerticalBox "VBox", HorizontalBox "HBox"].
	 * Lua puts a vertical panel's children into VBox and a horizontal one's into HBox (the other stays empty: zero size),
	 * sets the gap between them as box slot padding, and reorders them by taking them out and adding them back (box
	 * panels only append). Every container is self-hit-test-invisible: a panel never takes a click itself, while buttons
	 * inside it stay clickable. Functions:
	 *   SetBackground(R, G, B, A), SetBackgroundPadding(Padding)   as on the text widget
	 *   SetTag(NewTag: String)                                     CoreTag = NewTag
	 *   SetBackgroundMaterial(Material, R, G, B, A, Padding), SetBackgroundSolid()   story 2, as on the text widget
	 */
	UWidgetBlueprint* BuildPanel(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sPanel"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		CheckNames({TEXT("SetBackground"), TEXT("SetBackgroundPadding"), TEXT("SetTag"), TEXT("SetBackgroundMaterial"), TEXT("SetBackgroundSolid"), TEXT("SetBackgroundBox")});

		UWidgetTree* T = WBP->WidgetTree;
		UBorder* Background = T->ConstructWidget<UBorder>(UBorder::StaticClass(), TEXT("Background"));
		Background->SetBrushColor(FLinearColor(0.f, 0.f, 0.f, 0.f));
		Background->SetPadding(FMargin(0.f));
		Background->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Background->bIsVariable = true;
		T->RootWidget = Background;
		UOverlay* Layers = T->ConstructWidget<UOverlay>(UOverlay::StaticClass(), TEXT("Layers"));
		Layers->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		UBorderSlot* LayersSlot = CastChecked<UBorderSlot>(Background->AddChild(Layers));
		LayersSlot->SetPadding(FMargin(0.f));
		LayersSlot->SetHorizontalAlignment(HAlign_Fill);
		LayersSlot->SetVerticalAlignment(VAlign_Fill);
		UVerticalBox* VBox = T->ConstructWidget<UVerticalBox>(UVerticalBox::StaticClass(), TEXT("VBox"));
		UHorizontalBox* HBox = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("HBox"));
		for (UPanelWidget* Box : {static_cast<UPanelWidget*>(VBox), static_cast<UPanelWidget*>(HBox)})
		{
			Box->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
			Box->bIsVariable = true;
			UOverlaySlot* BoxSlot = CastChecked<UOverlaySlot>(Layers->AddChild(Box));
			BoxSlot->SetHorizontalAlignment(HAlign_Fill);
			BoxSlot->SetVerticalAlignment(VAlign_Fill);
		}
		WBP->OnVariableAdded(TEXT("Background"));
		WBP->OnVariableAdded(TEXT("Layers")); // every widget in the tree needs its GUID, variable or not
		WBP->OnVariableAdded(TEXT("VBox"));
		WBP->OnVariableAdded(TEXT("HBox"));

		// The functions need the compiled widget variables, so compile first.
		FFunc SetBg = AddSetBackground(WBP);
		FFunc SetPad = AddFunction(WBP, TEXT("SetBackgroundPadding"), {{TEXT("Padding"), RealT()}}, {});
		FFunc SetTag = AddTag(WBP);
		FMaterialFns Mat = AddBackgroundMaterial(WBP);
		if (!Compile(WBP)) return nullptr;
		FillBackground(WBP, SetBg, SetPad);
		FillTag(WBP, SetTag);
		FillBackgroundMaterial(WBP, Mat);
		if (!Compile(WBP) || !Save(WBP)) return nullptr;
		return WBP;
	}

	// ---------------------------------------------------------------- core story 27: keys and the focus look

	/** <Fn>(): Count = Count + 1 (the hookable function a bound event calls; it does nothing else). */
	void FillCounter(UBlueprint* BP, const FFunc& F, FName Count)
	{
		FGraph G(BP, F.G);
		UK2Node_VariableGet* GetCount = G.Get(Count);
		UK2Node_CallFunction* Add = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Add_IntInt));
		G.Link(GetCount, Count, Add, TEXT("A"));
		G.Default(Add, TEXT("B"), TEXT("1"));
		UK2Node_VariableSet* SetCount = G.Set(Count);
		G.Link(Add, PN_Ret, SetCount, Count);
		G.Chain({F.Entry, SetCount});
	}


	/** EqualEqual_KeyKey(Key pin, a fixed key); returns the node. */
	UK2Node_CallFunction* KeyIs(FGraph& G, UEdGraphPin* KeyPin, const FKey& Key)
	{
		UK2Node_CallFunction* Eq = G.Call(UKismetInputLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetInputLibrary, EqualEqual_KeyKey));
		G.Link(KeyPin, G.Pin(Eq, TEXT("A")));
		G.Default(Eq, TEXT("B"), Key.GetFName().ToString());
		return Eq;
	}

	/**
	 * A copy of a struct value (Src pin) through Break + Make, each member wired by name, with some members taken from
	 * another member of the source (Overrides: target member -> source member). Returns the Make node's output pin.
	 */
	UEdGraphPin* CopyStructWith(FGraph& G, UScriptStruct* Struct, UEdGraphPin* Src, const TMap<FName, FName>& Overrides)
	{
		FGraphNodeCreator<UK2Node_BreakStruct> BC(*G.G);
		UK2Node_BreakStruct* Br = BC.CreateNode(false);
		Br->StructType = Struct;
		G.Place(Br);
		BC.Finalize();
		UEdGraphPin* BrIn = nullptr;
		for (UEdGraphPin* P : Br->Pins) if (P->Direction == EGPD_Input) { BrIn = P; break; }
		checkf(BrIn, TEXT("No input pin on Break %s"), *Struct->GetName());
		G.Link(Src, BrIn);
		UK2Node_MakeStruct* Mk = G.MakeStruct(Struct);
		int32 Wired = 0;
		for (UEdGraphPin* P : Mk->Pins)
		{
			if (P->Direction != EGPD_Input || P->PinType.PinCategory == UEdGraphSchema_K2::PC_Exec) continue;
			const FName* From = Overrides.Find(P->PinName);
			UEdGraphPin* Out = Br->FindPin(From ? *From : P->PinName, EGPD_Output);
			if (Out) { G.Link(Out, P); ++Wired; }
		}
		checkf(Wired > 0, TEXT("Copying %s wired no member"), *Struct->GetName());
		return G.OnlyOutput(Mk);
	}

	/** A Break <Struct> node fed from Src; returns it (its output pins are named after the struct's members). */
	UK2Node_BreakStruct* BreakOf(FGraph& G, UScriptStruct* Struct, UEdGraphPin* Src)
	{
		FGraphNodeCreator<UK2Node_BreakStruct> BC(*G.G);
		UK2Node_BreakStruct* Br = BC.CreateNode(false);
		Br->StructType = Struct;
		G.Place(Br);
		BC.Finalize();
		UEdGraphPin* BrIn = nullptr;
		for (UEdGraphPin* P : Br->Pins) if (P->Direction == EGPD_Input) { BrIn = P; break; }
		checkf(BrIn, TEXT("No input pin on Break %s"), *Struct->GetName());
		G.Link(Src, BrIn);
		return Br;
	}

	/**
	 * UI design system story 1: a Make <Struct> whose members come from a Break of the same struct (by name), except
	 * the ones in Set (member -> a pin of the member's type). Returns the Make node's output pin.
	 */
	UEdGraphPin* MakeFromBreak(FGraph& G, UScriptStruct* Struct, UK2Node_BreakStruct* Br, const TMap<FName, UEdGraphPin*>& Set)
	{
		UK2Node_MakeStruct* Mk = G.MakeStruct(Struct);
		int32 Wired = 0, Overridden = 0;
		for (UEdGraphPin* P : Mk->Pins)
		{
			if (P->Direction != EGPD_Input || P->PinType.PinCategory == UEdGraphSchema_K2::PC_Exec) continue;
			if (UEdGraphPin* const* From = Set.Find(P->PinName)) { G.Link(*From, P); ++Overridden; continue; }
			UEdGraphPin* Out = Br->FindPin(P->PinName, EGPD_Output);
			if (Out) { G.Link(Out, P); ++Wired; }
		}
		checkf(Wired > 0 && Overridden == Set.Num(), TEXT("Making %s wired %d members and %d of %d overrides"), *Struct->GetName(),
			Wired, Overridden, Set.Num());
		return G.OnlyOutput(Mk);
	}

	/** A copy of a Slate brush (pin) with TintColor = Make SlateColor(SpecifiedColor = the colour pin); its output pin. */
	UEdGraphPin* BrushTinted(FGraph& G, UEdGraphPin* Brush, UEdGraphPin* LinearColor)
	{
		UK2Node_BreakStruct* Br = BreakOf(G, FSlateBrush::StaticStruct(), Brush);
		return MakeFromBreak(G, FSlateBrush::StaticStruct(), Br, {{GET_MEMBER_NAME_CHECKED(FSlateBrush, TintColor), SlateColorOf(G, LinearColor)}});
	}

	/**
	 * UI design system story 1: Button Var's style with some state brushes re-tinted (state member -> colour pin), then
	 * Var.SetStyle(it) and Var.SetBackgroundColor(white), so each tint is absolute (the background colour multiplies every
	 * brush). Returns the two call nodes in exec order.
	 */
	TPair<UK2Node_CallFunction*, UK2Node_CallFunction*> RetintButton(FGraph& G, FName Var, const TArray<TPair<FName, UEdGraphPin*>>& States)
	{
		UK2Node_VariableGet* GetBtn = G.Get(Var);
		FGraphNodeCreator<UK2Node_VariableGet> GC(*G.G);
		UK2Node_VariableGet* GetStyle = GC.CreateNode(false);
		GetStyle->VariableReference.SetExternalMember(TEXT("WidgetStyle"), UButton::StaticClass());
		G.Place(GetStyle);
		GC.Finalize();
		G.Link(GetBtn, Var, GetStyle, PN_Self);
		UK2Node_BreakStruct* Br = BreakOf(G, FButtonStyle::StaticStruct(), G.Pin(GetStyle, TEXT("WidgetStyle")));
		TMap<FName, UEdGraphPin*> Set;
		for (const TPair<FName, UEdGraphPin*>& S : States)
		{
			Set.Add(S.Key, BrushTinted(G, Br->FindPinChecked(S.Key, EGPD_Output), S.Value));
		}
		UEdGraphPin* Style = MakeFromBreak(G, FButtonStyle::StaticStruct(), Br, Set);
		UK2Node_CallFunction* SetS = G.Call(UButton::StaticClass(), GET_FUNCTION_NAME_CHECKED(UButton, SetStyle));
		G.Link(GetBtn, Var, SetS, PN_Self);
		G.Link(Style, G.Pin(SetS, TEXT("InStyle")));
		UK2Node_CallFunction* White = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, MakeColor));
		for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")}) G.Default(White, FName(Ch), TEXT("1.0"));
		UK2Node_CallFunction* Tint = G.Call(UButton::StaticClass(), GET_FUNCTION_NAME_CHECKED(UButton, SetBackgroundColor));
		G.Link(GetBtn, Var, Tint, PN_Self);
		G.Link(White, PN_Ret, Tint, TEXT("InBackgroundColor"));
		return {SetS, Tint};
	}

	/**
	 * UI design system story 2: Button Var's current style with some members replaced (member -> pin of its type), then
	 * Var.SetStyle(it). Returns the SetStyle call.
	 */
	UK2Node_CallFunction* RestyleButton(FGraph& G, FName Var, const TMap<FName, UEdGraphPin*>& Set)
	{
		UK2Node_VariableGet* GetBtn = G.Get(Var);
		FGraphNodeCreator<UK2Node_VariableGet> GC(*G.G);
		UK2Node_VariableGet* GetStyle = GC.CreateNode(false);
		GetStyle->VariableReference.SetExternalMember(TEXT("WidgetStyle"), UButton::StaticClass());
		G.Place(GetStyle);
		GC.Finalize();
		G.Link(GetBtn, Var, GetStyle, PN_Self);
		UK2Node_BreakStruct* Br = BreakOf(G, FButtonStyle::StaticStruct(), G.Pin(GetStyle, TEXT("WidgetStyle")));
		UEdGraphPin* Style = MakeFromBreak(G, FButtonStyle::StaticStruct(), Br, Set);
		UK2Node_CallFunction* SetS = G.Call(UButton::StaticClass(), GET_FUNCTION_NAME_CHECKED(UButton, SetStyle));
		G.Link(GetBtn, Var, SetS, PN_Self);
		G.Link(Style, G.Pin(SetS, TEXT("InStyle")));
		return SetS;
	}
	/** UI design system story 2: a Make ButtonStyle's pressed and hovered sounds from WBP_<Core>Button's sound variables. */
	void LinkSounds(FGraph& G, UK2Node_MakeStruct* Style)
	{
		UK2Node_VariableGet* GetP = G.Get(TEXT("PressedSound"));
		UK2Node_VariableGet* GetH = G.Get(TEXT("HoveredSound"));
		G.Link(G.Pin(GetP, TEXT("PressedSound")), G.Pin(Style, GET_MEMBER_NAME_CHECKED(FButtonStyle, PressedSlateSound)));
		G.Link(G.Pin(GetH, TEXT("HoveredSound")), G.Pin(Style, GET_MEMBER_NAME_CHECKED(FButtonStyle, HoveredSlateSound)));
	}
	/** UI design system story 2: SetSounds(Pressed, Hovered) on buttons without sound variables (the choice's arrows, a tab). */
	void FillButtonSounds(UBlueprint* BP, const FFunc& F, std::initializer_list<const TCHAR*> Buttons)
	{
		FGraph G(BP, F.G);
		UEdGraphPin* P = SoundOf(G, G.Pin(F.Entry, TEXT("Pressed")));
		UEdGraphPin* H = SoundOf(G, G.Pin(F.Entry, TEXT("Hovered")));
		TArray<UEdGraphNode*> Seq = {F.Entry};
		for (const TCHAR* B : Buttons)
		{
			Seq.Add(RestyleButton(G, FName(B), {{GET_MEMBER_NAME_CHECKED(FButtonStyle, PressedSlateSound), P},
				{GET_MEMBER_NAME_CHECKED(FButtonStyle, HoveredSlateSound), H}}));
		}
		for (int32 I = 1; I < Seq.Num(); ++I) G.Link(Seq[I - 1], PN_Then, Seq[I], PN_Exec);
	}
	FFunc AddSounds(UBlueprint* BP)
	{
		return AddFunction(BP, TEXT("SetSounds"), {{TEXT("Pressed"), ObjT(USoundBase::StaticClass())}, {TEXT("Hovered"), ObjT(USoundBase::StaticClass())}}, {});
	}

	// ---------------------------------------------------------------- UI design system story 8: flat state styles

	/** A Make SlateBrushOutlineSettings: radius 0 on every corner (FixedRadius), colour and width from the pins. Its output pin. */
	UEdGraphPin* OutlineOf(FGraph& G, UEdGraphPin* LinearColor, UEdGraphPin* Width)
	{
		UK2Node_MakeStruct* O = G.MakeStruct(FSlateBrushOutlineSettings::StaticStruct());
		G.Link(SlateColorOf(G, LinearColor), G.Pin(O, GET_MEMBER_NAME_CHECKED(FSlateBrushOutlineSettings, Color)));
		G.Link(Width, G.Pin(O, GET_MEMBER_NAME_CHECKED(FSlateBrushOutlineSettings, Width)));
		G.Default(O, GET_MEMBER_NAME_CHECKED(FSlateBrushOutlineSettings, CornerRadii), TEXT("(X=0.000000,Y=0.000000,Z=0.000000,W=0.000000)"));
		G.Default(O, GET_MEMBER_NAME_CHECKED(FSlateBrushOutlineSettings, RoundingType), TEXT("FixedRadius"));
		G.Default(O, GET_MEMBER_NAME_CHECKED(FSlateBrushOutlineSettings, bUseBrushTransparency), TEXT("false"));
		checkf(G.Pin(O, GET_MEMBER_NAME_CHECKED(FSlateBrushOutlineSettings, RoundingType))->DefaultValue == TEXT("FixedRadius")
			&& !G.Pin(O, GET_MEMBER_NAME_CHECKED(FSlateBrushOutlineSettings, CornerRadii))->DefaultValue.IsEmpty(), TEXT("The flat outline's defaults did not take"));
		return G.OnlyOutput(O);
	}
	/**
	 * A flat state brush: a RoundedBox with no resource (a solid face), tint Fill, the outline (radius 0) in Outline at
	 * Width; ImageSize from the pin when given (a game button keeps its own), else the brush default. Its output pin.
	 */
	UEdGraphPin* FlatBrushOf(FGraph& G, UEdGraphPin* Fill, UEdGraphPin* Outline, UEdGraphPin* Width, UEdGraphPin* ImageSize)
	{
		TArray<TPair<FName, UEdGraphPin*>> Links = {{GET_MEMBER_NAME_CHECKED(FSlateBrush, TintColor), SlateColorOf(G, Fill)},
			{GET_MEMBER_NAME_CHECKED(FSlateBrush, OutlineSettings), OutlineOf(G, Outline, Width)}};
		if (ImageSize) Links.Add({GET_MEMBER_NAME_CHECKED(FSlateBrush, ImageSize), ImageSize});
		return BrushOf(G, Links, {{GET_MEMBER_NAME_CHECKED(FSlateBrush, DrawAs), TEXT("RoundedBox")}});
	}
	/** The colour from four entry pins Prefix + R/G/B/A (ColorFrom's MakeColor); its output pin. */
	UEdGraphPin* ColorPin(FGraph& G, UEdGraphNode* Entry, const FString& Prefix) { return G.Pin(ColorFrom(G, Entry, Prefix), PN_Ret); }

	/**
	 * StyleFlat(Target: Button, per state S in N (normal), H (hovered), P (pressed), D (disabled): SR, SG, SB, SA (the face),
	 * SOR, SOG, SOB, SOA (the outline), SW (its width), SFR, SFG, SFB, SFA (the foreground: a label that uses the
	 * foreground colour, LabelUsesForeground), then Shift). Target's current style with each state's brush a flat
	 * RoundedBox (radius 0) of that face and outline, keeping each brush's image size, its four foreground colours, its
	 * PressedPadding = NormalPadding moved Shift down (top + Shift, bottom - Shift); its padding and sounds kept; then
	 * Target.SetStyle(it) and Target.SetBackgroundColor(white). It reads and writes only Target, so it is called on the
	 * class default object for a game button as well as on core's own Btn.
	 */
	FFunc AddStyleFlat(UBlueprint* BP)
	{
		FParams In = {{TEXT("Target"), ObjT(UButton::StaticClass())}};
		for (const TCHAR* S : {TEXT("N"), TEXT("H"), TEXT("P"), TEXT("D")})
		{
			for (const TCHAR* Part : {TEXT(""), TEXT("O")})
			{
				for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")}) In.Add({FName(FString(S) + Part + Ch), RealT()});
			}
			In.Add({FName(FString(S) + TEXT("W")), RealT()});
			for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")}) In.Add({FName(FString(S) + TEXT("F") + Ch), RealT()});
		}
		In.Add({TEXT("Shift"), RealT()});
		return AddFunction(BP, TEXT("StyleFlat"), In, {});
	}
	void FillStyleFlat(UBlueprint* BP, const FFunc& F)
	{
		FGraph G(BP, F.G);
		UEdGraphPin* Target = G.Pin(F.Entry, TEXT("Target"));
		FGraphNodeCreator<UK2Node_VariableGet> GC(*G.G);
		UK2Node_VariableGet* GetStyle = GC.CreateNode(false);
		GetStyle->VariableReference.SetExternalMember(TEXT("WidgetStyle"), UButton::StaticClass());
		G.Place(GetStyle);
		GC.Finalize();
		G.Link(Target, G.Pin(GetStyle, PN_Self));
		UK2Node_BreakStruct* Br = BreakOf(G, FButtonStyle::StaticStruct(), G.Pin(GetStyle, TEXT("WidgetStyle")));
		TMap<FName, UEdGraphPin*> Set;
		const TPair<FName, FName> States[] = {
			{GET_MEMBER_NAME_CHECKED(FButtonStyle, Normal), GET_MEMBER_NAME_CHECKED(FButtonStyle, NormalForeground)},
			{GET_MEMBER_NAME_CHECKED(FButtonStyle, Hovered), GET_MEMBER_NAME_CHECKED(FButtonStyle, HoveredForeground)},
			{GET_MEMBER_NAME_CHECKED(FButtonStyle, Pressed), GET_MEMBER_NAME_CHECKED(FButtonStyle, PressedForeground)},
			{GET_MEMBER_NAME_CHECKED(FButtonStyle, Disabled), GET_MEMBER_NAME_CHECKED(FButtonStyle, DisabledForeground)}};
		const TCHAR* Prefix[] = {TEXT("N"), TEXT("H"), TEXT("P"), TEXT("D")};
		for (int32 I = 0; I < 4; ++I)
		{
			const FString P = Prefix[I];
			UK2Node_BreakStruct* Old = BreakOf(G, FSlateBrush::StaticStruct(), Br->FindPinChecked(States[I].Key, EGPD_Output));
			Set.Add(States[I].Key, FlatBrushOf(G, ColorPin(G, F.Entry, P), ColorPin(G, F.Entry, P + TEXT("O")), G.Pin(F.Entry, FName(P + TEXT("W"))),
				Old->FindPinChecked(GET_MEMBER_NAME_CHECKED(FSlateBrush, ImageSize), EGPD_Output)));
			Set.Add(States[I].Value, SlateColorOf(G, ColorPin(G, F.Entry, P + TEXT("F"))));
		}
		UK2Node_BreakStruct* Pad = BreakOf(G, FMargin::StaticStruct(), Br->FindPinChecked(GET_MEMBER_NAME_CHECKED(FButtonStyle, NormalPadding), EGPD_Output));
		UK2Node_CallFunction* Down = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Add_DoubleDouble));
		G.Link(Pad->FindPinChecked(GET_MEMBER_NAME_CHECKED(FMargin, Top), EGPD_Output), G.Pin(Down, TEXT("A")));
		G.Link(F.Entry, TEXT("Shift"), Down, TEXT("B"));
		UK2Node_CallFunction* Up = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Subtract_DoubleDouble));
		G.Link(Pad->FindPinChecked(GET_MEMBER_NAME_CHECKED(FMargin, Bottom), EGPD_Output), G.Pin(Up, TEXT("A")));
		G.Link(F.Entry, TEXT("Shift"), Up, TEXT("B"));
		Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, PressedPadding), MarginOf(G, Pad->FindPinChecked(GET_MEMBER_NAME_CHECKED(FMargin, Left), EGPD_Output),
			G.Pin(Down, PN_Ret), Pad->FindPinChecked(GET_MEMBER_NAME_CHECKED(FMargin, Right), EGPD_Output), G.Pin(Up, PN_Ret)));
		UEdGraphPin* Style = MakeFromBreak(G, FButtonStyle::StaticStruct(), Br, Set);
		UK2Node_CallFunction* SetS = G.Call(UButton::StaticClass(), GET_FUNCTION_NAME_CHECKED(UButton, SetStyle));
		G.Link(Target, G.Pin(SetS, PN_Self));
		G.Link(Style, G.Pin(SetS, TEXT("InStyle")));
		UK2Node_CallFunction* White = ConstColor(G, 1.f, 1.f, 1.f, 1.f);
		UK2Node_CallFunction* Tint = G.Call(UButton::StaticClass(), GET_FUNCTION_NAME_CHECKED(UButton, SetBackgroundColor));
		G.Link(Target, G.Pin(Tint, PN_Self));
		G.Link(White, PN_Ret, Tint, TEXT("InBackgroundColor"));
		G.Chain({F.Entry, SetS, Tint});
	}
	/**
	 * CopyButtonStyle(From, To: Button): To.SetStyle(From's style), To.SetBackgroundColor(From's). A game button's restore
	 * from its archetype (the screen class's WidgetTree template, never changed); called on the class default object.
	 */
	FFunc AddCopyButtonStyle(UBlueprint* BP)
	{
		return AddFunction(BP, TEXT("CopyButtonStyle"), {{TEXT("From"), ObjT(UButton::StaticClass())}, {TEXT("To"), ObjT(UButton::StaticClass())}}, {});
	}
	void FillCopyButtonStyle(UBlueprint* BP, const FFunc& F)
	{
		FGraph G(BP, F.G);
		FGraphNodeCreator<UK2Node_VariableGet> GC(*G.G);
		UK2Node_VariableGet* GetStyle = GC.CreateNode(false);
		GetStyle->VariableReference.SetExternalMember(TEXT("WidgetStyle"), UButton::StaticClass());
		G.Place(GetStyle);
		GC.Finalize();
		G.Link(G.Pin(F.Entry, TEXT("From")), G.Pin(GetStyle, PN_Self));
		UK2Node_CallFunction* SetS = G.Call(UButton::StaticClass(), GET_FUNCTION_NAME_CHECKED(UButton, SetStyle));
		G.Link(G.Pin(F.Entry, TEXT("To")), G.Pin(SetS, PN_Self));
		G.Link(G.Pin(GetStyle, TEXT("WidgetStyle")), G.Pin(SetS, TEXT("InStyle")));
		// BackgroundColor has no getter function: read the property (BlueprintReadWrite)
		FGraphNodeCreator<UK2Node_VariableGet> BC(*G.G);
		UK2Node_VariableGet* GetBg = BC.CreateNode(false);
		GetBg->VariableReference.SetExternalMember(TEXT("BackgroundColor"), UButton::StaticClass());
		G.Place(GetBg);
		BC.Finalize();
		G.Link(G.Pin(F.Entry, TEXT("From")), G.Pin(GetBg, PN_Self));
		UK2Node_CallFunction* SetBg = G.Call(UButton::StaticClass(), GET_FUNCTION_NAME_CHECKED(UButton, SetBackgroundColor));
		G.Link(G.Pin(F.Entry, TEXT("To")), G.Pin(SetBg, PN_Self));
		G.Link(G.Pin(GetBg, TEXT("BackgroundColor")), G.Pin(SetBg, TEXT("InBackgroundColor")));
		G.Chain({F.Entry, SetS, SetBg});
	}
	/**
	 * Design language ticket 46: StyleCheckBox(Target: CheckBox, OffTexture, OnTexture: Texture2D, F (unticked), L (unticked
	 * hovered or pressed) and C (ticked) RGBA). Target's current style with each of the nine state brushes a new Image brush of
	 * that state's texture and tint, keeping that brush's image size (unticked: Off texture, F then L, L; ticked: On texture,
	 * C in all three; undetermined as unticked); the other style members kept. Written to WidgetStyle (Slate holds a pointer
	 * to it; a new brush has no cached handle), then Target redrawn. Called on the class default object for a game check box.
	 */
	FFunc AddStyleCheckBox(UBlueprint* BP)
	{
		FParams In = {{TEXT("Target"), ObjT(UCheckBox::StaticClass())}, {TEXT("OffTexture"), ObjT(UTexture2D::StaticClass())},
			{TEXT("OnTexture"), ObjT(UTexture2D::StaticClass())}};
		for (const TCHAR* P : {TEXT("F"), TEXT("L"), TEXT("C")})
		{
			for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")}) In.Add({FName(FString(P) + Ch), RealT()});
		}
		return AddFunction(BP, TEXT("StyleCheckBox"), In, {});
	}
	/** A Get of Target's WidgetStyle (UCheckBox); its output pin. */
	UEdGraphPin* CheckStyleOf(FGraph& G, UEdGraphPin* Target)
	{
		FGraphNodeCreator<UK2Node_VariableGet> GC(*G.G);
		UK2Node_VariableGet* GetStyle = GC.CreateNode(false);
		GetStyle->VariableReference.SetExternalMember(TEXT("WidgetStyle"), UCheckBox::StaticClass());
		G.Place(GetStyle);
		GC.Finalize();
		G.Link(Target, G.Pin(GetStyle, PN_Self));
		return G.Pin(GetStyle, TEXT("WidgetStyle"));
	}
	/** Target.WidgetStyle = Style, then Target.InvalidateLayoutAndVolatility(), chained from Entry. */
	void SetCheckStyle(FGraph& G, UK2Node_FunctionEntry* Entry, UEdGraphPin* Target, UEdGraphPin* Style)
	{
		FGraphNodeCreator<UK2Node_VariableSet> SC(*G.G);
		UK2Node_VariableSet* SetStyle = SC.CreateNode(false);
		SetStyle->VariableReference.SetExternalMember(TEXT("WidgetStyle"), UCheckBox::StaticClass());
		G.Place(SetStyle);
		SC.Finalize();
		G.Link(Target, G.Pin(SetStyle, PN_Self));
		G.Link(Style, G.Pin(SetStyle, TEXT("WidgetStyle")));
		UK2Node_CallFunction* Redraw = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, InvalidateLayoutAndVolatility));
		G.Link(Target, G.Pin(Redraw, PN_Self));
		G.Chain({Entry, SetStyle, Redraw});
	}
	void FillStyleCheckBox(UBlueprint* BP, const FFunc& F)
	{
		FGraph G(BP, F.G);
		UEdGraphPin* Target = G.Pin(F.Entry, TEXT("Target"));
		UK2Node_BreakStruct* Br = BreakOf(G, FCheckBoxStyle::StaticStruct(), CheckStyleOf(G, Target));
		struct FState { FName Member; const TCHAR* Texture; const TCHAR* Tint; };
		const FState States[] = {
			{GET_MEMBER_NAME_CHECKED(FCheckBoxStyle, UncheckedImage), TEXT("OffTexture"), TEXT("F")},
			{GET_MEMBER_NAME_CHECKED(FCheckBoxStyle, UncheckedHoveredImage), TEXT("OffTexture"), TEXT("L")},
			{GET_MEMBER_NAME_CHECKED(FCheckBoxStyle, UncheckedPressedImage), TEXT("OffTexture"), TEXT("L")},
			{GET_MEMBER_NAME_CHECKED(FCheckBoxStyle, CheckedImage), TEXT("OnTexture"), TEXT("C")},
			{GET_MEMBER_NAME_CHECKED(FCheckBoxStyle, CheckedHoveredImage), TEXT("OnTexture"), TEXT("C")},
			{GET_MEMBER_NAME_CHECKED(FCheckBoxStyle, CheckedPressedImage), TEXT("OnTexture"), TEXT("C")},
			{GET_MEMBER_NAME_CHECKED(FCheckBoxStyle, UndeterminedImage), TEXT("OffTexture"), TEXT("F")},
			{GET_MEMBER_NAME_CHECKED(FCheckBoxStyle, UndeterminedHoveredImage), TEXT("OffTexture"), TEXT("L")},
			{GET_MEMBER_NAME_CHECKED(FCheckBoxStyle, UndeterminedPressedImage), TEXT("OffTexture"), TEXT("L")}};
		TMap<FName, UEdGraphPin*> Set;
		for (const FState& S : States)
		{
			UK2Node_BreakStruct* Old = BreakOf(G, FSlateBrush::StaticStruct(), Br->FindPinChecked(S.Member, EGPD_Output));
			Set.Add(S.Member, BrushOf(G, {{FName(TEXT("ResourceObject")), G.Pin(F.Entry, FName(S.Texture))},
				{GET_MEMBER_NAME_CHECKED(FSlateBrush, TintColor), SlateColorOf(G, ColorPin(G, F.Entry, S.Tint))},
				{GET_MEMBER_NAME_CHECKED(FSlateBrush, ImageSize), Old->FindPinChecked(GET_MEMBER_NAME_CHECKED(FSlateBrush, ImageSize), EGPD_Output)}}, {}));
		}
		SetCheckStyle(G, F.Entry, Target, MakeFromBreak(G, FCheckBoxStyle::StaticStruct(), Br, Set));
	}
	/** CopyCheckBoxStyle(From, To: CheckBox): To.WidgetStyle = From.WidgetStyle (a restore from an archetype). */
	FFunc AddCopyCheckBoxStyle(UBlueprint* BP)
	{
		return AddFunction(BP, TEXT("CopyCheckBoxStyle"), {{TEXT("From"), ObjT(UCheckBox::StaticClass())}, {TEXT("To"), ObjT(UCheckBox::StaticClass())}}, {});
	}
	void FillCopyCheckBoxStyle(UBlueprint* BP, const FFunc& F)
	{
		FGraph G(BP, F.G);
		SetCheckStyle(G, F.Entry, G.Pin(F.Entry, TEXT("To")), CheckStyleOf(G, G.Pin(F.Entry, TEXT("From"))));
	}
	/** A Make SlateColor that uses the widget's foreground colour (ColorUseRule UseColor_Foreground); its output pin. */
	UEdGraphPin* ForegroundColorOf(FGraph& G)
	{
		UK2Node_MakeStruct* Color = G.MakeStruct(FSlateColor::StaticStruct());
		G.Default(Color, FName(TEXT("SpecifiedColor")), WhiteColor);
		G.Default(Color, FName(TEXT("ColorUseRule")), TEXT("UseColor_Foreground"));
		const FString Rule = G.Pin(Color, FName(TEXT("ColorUseRule")))->DefaultValue;
		UE_LOG(LogCoreGen, Display, TEXT("FOREGROUND label colour rule %s"), *Rule);
		checkf(Rule == TEXT("UseColor_Foreground"), TEXT("The foreground colour rule did not take (%s)"), *Rule);
		return G.OnlyOutput(Color);
	}
	/** LabelUsesForeground(Label: TextBlock): Label.SetColorAndOpacity(the foreground rule), so its button's style colours it. */
	FFunc AddLabelUsesForeground(UBlueprint* BP)
	{
		return AddFunction(BP, TEXT("LabelUsesForeground"), {{TEXT("Label"), ObjT(UTextBlock::StaticClass())}}, {});
	}
	void FillLabelUsesForeground(UBlueprint* BP, const FFunc& F)
	{
		FGraph G(BP, F.G);
		UK2Node_CallFunction* SetC = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetColorAndOpacity));
		G.Link(G.Pin(F.Entry, TEXT("Label")), G.Pin(SetC, PN_Self));
		G.Link(ForegroundColorOf(G), G.Pin(SetC, TEXT("InColorAndOpacity")));
		G.Chain({F.Entry, SetC});
	}
	/**
	 * WBP_<Core>Button only: PrevThen -> (LabelForeground ? Next : SetC -> Next): while the label uses the foreground rule
	 * (SetLabelForeground), the generated hover, press, focus and colour functions leave the label's colour alone.
	 */
	UK2Node_IfThenElse* GatedLabel(FGraph& G, UEdGraphPin* PrevThen, UEdGraphNode* SetC, UEdGraphNode* Next)
	{
		UK2Node_VariableGet* GetLF = G.Get(TEXT("LabelForeground"));
		UK2Node_IfThenElse* Br = G.Branch();
		G.Link(GetLF, TEXT("LabelForeground"), Br, UEdGraphSchema_K2::PN_Condition);
		G.Link(PrevThen, G.Pin(Br, PN_Exec));
		G.Link(Br, UEdGraphSchema_K2::PN_Then, Next, PN_Exec);
		G.Link(Br, UEdGraphSchema_K2::PN_Else, SetC, PN_Exec);
		G.Link(SetC, PN_Then, Next, PN_Exec);
		return Br;
	}

	/**
	 * The window's key override, UUserWidget::OnPreviewKeyDown (a BlueprintImplementableEvent with a return value, so a
	 * function graph): NavDir and NavAction from the key event (as ints), Escape and Gamepad_FaceButton_Right always
	 * Back, NavKey (UI-18: the window's action key: 1-5 for the pad's X, Y, LB (or Q), RB (or E), R3; story 38: 6-10 for Delete, Shift+Delete, Ctrl+F, F2, F1; else 0),
	 * NavHandled = false, then NavFn() (the hookable counter), then Handled iff NavHandled.
	 * Core story 27, measured in the VM: OnKeyDown never sees the arrow keys. SWidget::OnKeyDown of any focusable widget
	 * (the focused Button) answers a navigation key with Handled plus Slate's own navigation request, so nothing bubbles
	 * to the window. The preview pass tunnels from the window down to the focused widget first; Lua leaves a key it
	 * doesn't handle (Accept on a Button, any key while a text box has focus) to the focused widget.
	 * Core story 38: the same graph as the OnKeyUp override (Override), calling <Core>_OnNavUp: a key's release that no
	 * focused widget handled (a Button handles its own Accept release) bubbles to the window; Lua drops a held row there.
	 */
	bool AddKeyDown(UWidgetBlueprint* WBP, FName NavFn, FName Override = TEXT("OnPreviewKeyDown"))
	{
		UEdGraph* Gr = FBlueprintEditorUtils::CreateNewGraph(WBP, Override, UEdGraph::StaticClass(), UEdGraphSchema_K2::StaticClass());
		FBlueprintEditorUtils::AddFunctionGraph<UClass>(WBP, Gr, /*bIsUserCreated*/ false, UUserWidget::StaticClass());
		TArray<UK2Node_FunctionEntry*> Entries;
		Gr->GetNodesOfClass(Entries);
		TArray<UK2Node_FunctionResult*> Results;
		Gr->GetNodesOfClass(Results);
		if (Entries.Num() != 1 || Results.Num() != 1)
		{
			UE_LOG(LogCoreGen, Error, TEXT("SCREEN: the %s override has %d entry and %d result nodes (want 1 and 1)"), *Override.ToString(), Entries.Num(), Results.Num());
			return false;
		}
		UK2Node_FunctionEntry* Entry = Entries[0];
		UK2Node_FunctionResult* Yes = Results[0];
		for (UEdGraphPin* P : Entry->Pins) if (P->PinType.PinCategory == UEdGraphSchema_K2::PC_Exec) P->BreakAllPinLinks();
		FGraph G(WBP, Gr);
		G.X = 400;
		UEdGraphPin* Ev = G.Pin(Entry, TEXT("InKeyEvent"));
		UK2Node_CallFunction* Dir = G.Call(UKismetInputLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetInputLibrary, Key_GetNavigationDirectionFromKey));
		G.Link(Ev, G.Pin(Dir, TEXT("InKeyEvent")));
		UK2Node_CallFunction* DirInt = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Conv_ByteToInt));
		G.Link(G.Pin(Dir, PN_Ret), G.Pin(DirInt, TEXT("InByte")));
		UK2Node_VariableSet* SetDir = G.Set(TEXT("NavDir"));
		G.Link(DirInt, PN_Ret, SetDir, TEXT("NavDir"));
		UK2Node_CallFunction* Act = G.Call(UKismetInputLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetInputLibrary, Key_GetNavigationActionFromKey));
		G.Link(Ev, G.Pin(Act, TEXT("InKeyEvent")));
		UK2Node_CallFunction* ActInt = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Conv_ByteToInt));
		G.Link(G.Pin(Act, PN_Ret), G.Pin(ActInt, TEXT("InByte")));
		UK2Node_CallFunction* Key = G.Call(UKismetInputLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetInputLibrary, GetKey));
		G.Link(Ev, G.Pin(Key, TEXT("Input")));
		UK2Node_CallFunction* Esc = KeyIs(G, G.Pin(Key, PN_Ret), EKeys::Escape);
		UK2Node_CallFunction* PadB = KeyIs(G, G.Pin(Key, PN_Ret), EKeys::Gamepad_FaceButton_Right);
		UK2Node_CallFunction* Or = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, BooleanOR));
		G.Link(Esc, PN_Ret, Or, TEXT("A"));
		G.Link(PadB, PN_Ret, Or, TEXT("B"));
		UK2Node_CallFunction* Sel = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, SelectInt));
		G.Default(Sel, TEXT("A"), TEXT("1")); // EUINavigationAction::Back
		G.Link(ActInt, PN_Ret, Sel, TEXT("B"));
		G.Link(Or, PN_Ret, Sel, TEXT("bPickA"));
		UK2Node_VariableSet* SetAct = G.Set(TEXT("NavAction"));
		G.Link(Sel, PN_Ret, SetAct, TEXT("NavAction"));
		// Mod Manager v2 story 9 (UI-18): NavKey, the window's action key: 1 Gamepad_FaceButton_Left, 2
		// Gamepad_FaceButton_Top, 3 Gamepad_LeftShoulder or Q, 4 Gamepad_RightShoulder or E, 5 Gamepad_RightThumbstick
		// (UI design system story 9: a filter line's CLEAR), else 0. UI design system story 38 (one keyboard map): no
		// printable key but Q and E is an action any more (X, Y and R are not); the keyboard's keys are read from the key
		// event with its modifier state, never from text: 6 Delete (Shift not down: reset the row), 7 Delete with Shift
		// down (reset the tab), 8 F with Control down (search), 9 F2 (details), 10 F1 (full text). A chain of SelectInt
		// from the last code inwards (the first listed code wins): Select(code if its test else the chain after it).
		UK2Node_CallFunction* ShiftDown = G.Call(UKismetInputLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetInputLibrary, InputEvent_IsShiftDown));
		G.Link(Ev, G.Pin(ShiftDown, TEXT("Input")));
		UK2Node_CallFunction* CtrlDown = G.Call(UKismetInputLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetInputLibrary, InputEvent_IsControlDown));
		G.Link(Ev, G.Pin(CtrlDown, TEXT("Input")));
		auto Either = [&](UK2Node_CallFunction* A, UK2Node_CallFunction* B)
		{
			UK2Node_CallFunction* Or2 = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, BooleanOR));
			G.Link(A, PN_Ret, Or2, TEXT("A"));
			G.Link(B, PN_Ret, Or2, TEXT("B"));
			return Or2;
		};
		auto Both = [&](UK2Node_CallFunction* A, UK2Node_CallFunction* B)
		{
			UK2Node_CallFunction* And2 = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, BooleanAND));
			G.Link(A, PN_Ret, And2, TEXT("A"));
			G.Link(B, PN_Ret, And2, TEXT("B"));
			return And2;
		};
		UK2Node_CallFunction* NotShift = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Not_PreBool));
		G.Link(ShiftDown, PN_Ret, NotShift, TEXT("A"));
		UK2Node_CallFunction* IsDelete = KeyIs(G, G.Pin(Key, PN_Ret), EKeys::Delete);
		UK2Node_CallFunction* IsF = KeyIs(G, G.Pin(Key, PN_Ret), EKeys::F);
		TArray<UK2Node_CallFunction*> Tests;
		Tests.Add(KeyIs(G, G.Pin(Key, PN_Ret), EKeys::Gamepad_FaceButton_Left));                                                             // 1
		Tests.Add(KeyIs(G, G.Pin(Key, PN_Ret), EKeys::Gamepad_FaceButton_Top));                                                              // 2
		Tests.Add(Either(KeyIs(G, G.Pin(Key, PN_Ret), EKeys::Gamepad_LeftShoulder), KeyIs(G, G.Pin(Key, PN_Ret), EKeys::Q)));                 // 3
		Tests.Add(Either(KeyIs(G, G.Pin(Key, PN_Ret), EKeys::Gamepad_RightShoulder), KeyIs(G, G.Pin(Key, PN_Ret), EKeys::E)));                // 4
		Tests.Add(KeyIs(G, G.Pin(Key, PN_Ret), EKeys::Gamepad_RightThumbstick));                                                             // 5
		Tests.Add(Both(IsDelete, NotShift));                                                                                                 // 6
		Tests.Add(Both(KeyIs(G, G.Pin(Key, PN_Ret), EKeys::Delete), ShiftDown));                                                             // 7
		Tests.Add(Both(IsF, CtrlDown));                                                                                                      // 8
		Tests.Add(KeyIs(G, G.Pin(Key, PN_Ret), EKeys::F2));                                                                                  // 9
		Tests.Add(KeyIs(G, G.Pin(Key, PN_Ret), EKeys::F1));                                                                                  // 10
		UK2Node_CallFunction* KeySel = nullptr;
		for (int32 I = Tests.Num() - 1; I >= 0; --I)
		{
			UK2Node_CallFunction* Pick = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, SelectInt));
			G.Default(Pick, TEXT("A"), FString::FromInt(I + 1));
			if (KeySel) G.Link(KeySel, PN_Ret, Pick, TEXT("B"));
			else G.Default(Pick, TEXT("B"), TEXT("0"));
			G.Link(Tests[I], PN_Ret, Pick, TEXT("bPickA"));
			KeySel = Pick;
		}
		UK2Node_VariableSet* SetKey = G.Set(TEXT("NavKey"));
		G.Link(KeySel, PN_Ret, SetKey, TEXT("NavKey"));
		UK2Node_VariableSet* SetH = G.Set(TEXT("NavHandled"));
		G.Default(SetH, TEXT("NavHandled"), TEXT("false"));
		UK2Node_CallFunction* Call = G.CallSelf(NavFn);
		UK2Node_VariableGet* GetH = G.Get(TEXT("NavHandled"));
		UK2Node_IfThenElse* Br = G.Branch();
		G.Link(GetH, TEXT("NavHandled"), Br, UEdGraphSchema_K2::PN_Condition);
		G.Chain({Entry, SetDir, SetAct, SetKey, SetH, Call, Br});
		UK2Node_CallFunction* H = G.Call(UWidgetBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidgetBlueprintLibrary, Handled));
		G.Link(Br, UEdGraphSchema_K2::PN_Then, Yes, PN_Exec);
		G.Link(H, PN_Ret, Yes, PN_Ret);
		G.Place(Yes);
		FGraphNodeCreator<UK2Node_FunctionResult> RC(*Gr);
		UK2Node_FunctionResult* No = RC.CreateNode(false);
		No->FunctionReference = Yes->FunctionReference;
		G.Place(No);
		No->NodePosY = 200;
		RC.Finalize();
		UK2Node_CallFunction* U = G.Call(UWidgetBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidgetBlueprintLibrary, Unhandled));
		G.Link(Br, UEdGraphSchema_K2::PN_Else, No, PN_Exec);
		G.Link(U, PN_Ret, No, PN_Ret);
		return true;
	}

	/**
	 * Core story 38: an override of one of UUserWidget's events that has a return value or an out parameter (a function
	 * graph, as OnPreviewKeyDown): its graph, its entry node and its one result node (made when the graph has none).
	 */
	bool OverrideGraph(UWidgetBlueprint* WBP, FName Name, UEdGraph*& Gr, UK2Node_FunctionEntry*& Entry, UK2Node_FunctionResult*& Result)
	{
		Gr = FBlueprintEditorUtils::CreateNewGraph(WBP, Name, UEdGraph::StaticClass(), UEdGraphSchema_K2::StaticClass());
		FBlueprintEditorUtils::AddFunctionGraph<UClass>(WBP, Gr, /*bIsUserCreated*/ false, UUserWidget::StaticClass());
		TArray<UK2Node_FunctionEntry*> Entries;
		Gr->GetNodesOfClass(Entries);
		TArray<UK2Node_FunctionResult*> Results;
		Gr->GetNodesOfClass(Results);
		if (Entries.Num() != 1 || Results.Num() > 1)
		{
			UE_LOG(LogCoreGen, Error, TEXT("%s: the %s override has %d entry and %d result nodes (want 1 and at most 1)"), *WBP->GetName(), *Name.ToString(), Entries.Num(), Results.Num());
			return false;
		}
		Entry = Entries[0];
		for (UEdGraphPin* P : Entry->Pins) if (P->PinType.PinCategory == UEdGraphSchema_K2::PC_Exec) P->BreakAllPinLinks();
		if (Results.Num() == 1)
		{
			Result = Results[0];
		}
		else
		{
			FGraphNodeCreator<UK2Node_FunctionResult> RC(*Gr);
			Result = RC.CreateNode(false);
			Result->FunctionReference = Entry->FunctionReference;
			RC.Finalize();
		}
		for (UEdGraphPin* P : Result->Pins) if (P->PinType.PinCategory == UEdGraphSchema_K2::PC_Exec) P->BreakAllPinLinks();
		return true;
	}

	/** A second result node of an override graph (the else path), placed by G. */
	UK2Node_FunctionResult* ExtraResult(FGraph& G, UK2Node_FunctionResult* Like)
	{
		FGraphNodeCreator<UK2Node_FunctionResult> RC(*G.G);
		UK2Node_FunctionResult* N = RC.CreateNode(false);
		N->FunctionReference = Like->FunctionReference;
		G.Place(N);
		N->NodePosY = 200;
		RC.Finalize();
		return N;
	}

	/** theme.game.textHover / theme.game.text: a content tint that draws the game's text colour in its hover colour. */
	const TCHAR* FocusTint = TEXT("(R=1.170732,G=1.141176,B=1.119048,A=1.000000)");

	/**
	 * SetFocusLook(Focused: Bool) on a widget with a Border "Background" around its content (the choice, the slider's
	 * number box): Background.SetContentColorAndOpacity(Focused ? FocusTint : white), so the game's text colour inside
	 * draws in its hover colour.
	 */
	FFunc AddTintFocusLook(UBlueprint* BP)
	{
		return AddFunction(BP, TEXT("SetFocusLook"), {{TEXT("Focused"), BoolT()}}, {});
	}
	void FillTintFocusLook(UBlueprint* BP, const FFunc& F)
	{
		FGraph G(BP, F.G);
		UK2Node_CallFunction* Pick = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, SelectColor));
		G.Default(Pick, TEXT("A"), FocusTint);
		G.Default(Pick, TEXT("B"), WhiteColor);
		G.Link(F.Entry, TEXT("Focused"), Pick, TEXT("bPickA"));
		UK2Node_VariableGet* GetBg = G.Get(TEXT("Background"));
		UK2Node_CallFunction* Set = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetContentColorAndOpacity));
		G.Link(GetBg, TEXT("Background"), Set, PN_Self);
		G.Link(Pick, PN_Ret, Set, TEXT("InContentColorAndOpacity"));
		G.Chain({F.Entry, Set});
	}

	/**
	 * WBP_<Core>Button (story 15): SizeBox "Box" (story 2) -> Button "Btn" -> HorizontalBox "Content" (core story 24) ->
	 * [SizeBox "IconBox" (collapsed until SetIcon) -> Overlay "IconStack" (core story 42) -> [Image "IconBack",
	 * Image "Icon"]], Spacer "IconGap" (8 x 1, collapsed), TextBlock "Label" (white, drop shadow, size 18, centred). Lua
	 * makes an icon-only button by collapsing Label and IconGap and setting Box's width and height overrides to the
	 * icon's size, and shows IconGap for an icon with a label. Functions:
	 *   SetLabel(NewLabel: String)          Label.SetText(NewLabel)
	 *   SetEnabledState(Enabled: Bool)      Btn.SetIsEnabled(Enabled) (a disabled button never fires OnClicked)
	 *   SetColors(NR, NG, NB, NA, HR, HG, HB, HA, PR, PG, PB, PA, Padding: Float)
	 *                                       Btn.SetStyle: a solid brush per state (normal and disabled N, hovered H,
	 *                                       pressed P) and the same padding all round in both padding slots; story 2:
	 *                                       also Btn.SetBackgroundColor(white) and Box.SetMinDesiredHeight(0), so a
	 *                                       plain style after a game one looks plain again
	 *   SetMaterials(Normal, Hover: MaterialInterface, R, G, B, A, PadL, PadT, PadR, PadB, MinHeight: Float)   story 2
	 *                                       Btn.SetStyle(normal and disabled from Normal, hovered and pressed from
	 *                                       Hover, padding L/T/R/B), Btn.SetBackgroundColor((R, G, B, A)) (the tint),
	 *                                       Box.SetMinDesiredHeight(MinHeight)
	 *   SetLabelLook(Font: Object, Size, NR, NG, NB, NA, HR, HG, HB, HA, ShadowA: Float)   story 2
	 *                                       NormalTextColor/HoverTextColor = N/H, Label font (Font, Size), colour N,
	 *                                       shadow (0, 0, 0, ShadowA). Btn.OnHovered sets the label to HoverTextColor,
	 *                                       OnUnhovered to NormalTextColor (both white by default: no visible change)
	 *   SetTag(NewTag: String)              CoreTag = NewTag
	 *   <Core>_OnClicked()                  ClickCount += 1. The button's OnClicked calls it and nothing else; each
	 *                                       dependent's Lua post-hooks it by full path (bp-spike's NNSpike_OnClicked)
	 * Core story 24 (icons, dimmed):
	 *   SetIcon(Texture: Object, W, H: Float)   IconBox width/height overrides W/H, Icon's brush resource = Texture,
	 *                                       IconBox HitTestInvisible (shown)
	 *   ClearIcon()                         IconBox Collapsed, Icon's brush resource cleared
	 *   SetContentColors(NR, NG, NB, NA, HR, HG, HB, HA: Float)   NormalTextColor/HoverTextColor = N/H, Label and Icon
	 *                                       drawn now in H while Btn is hovered or FocusLook is on (UI design system
	 *                                       story 29: the colour of the face they sit on), else in N;
	 *                                       Btn.OnHovered/OnUnhovered colour the Icon like the Label
	 *                                       (SetLabelLook colours the Icon too)
	 * Core story 27 (keyboard and gamepad focus):
	 *   SetFocusLook(Focused: Bool)         on: SavedStyle = Btn's style, Btn shows it with Normal = Hovered (the hover
	 *                                       brush while focused), Label and Icon in HoverTextColor; off: SavedStyle back,
	 *                                       NormalTextColor. Nothing when FocusLook already equals Focused; SetColors and
	 *                                       SetMaterials (a fresh style) turn FocusLook off, SetContentColors and
	 *                                       OnUnhovered keep the hover colour while it is on
	 * Core story 42 (a chipped checkbox keeps its dark inside):
	 *   SetIconBack(Show: Bool, R, G, B, A: Float)   IconBack (a solid box behind Icon, filling IconBox; Collapsed by
	 *                                       default) in colour (R, G, B, A), HitTestInvisible when Show, else Collapsed.
	 *                                       Lua shows it only behind a chipped checkbox, so its transparent inside stays
	 *                                       dark on the light chip. It changes no size: IconBox's overrides size it
	 * UI design system story 1 (the game's hover and pressed alphas, a checkbox's pressed tint; the defaults unchanged):
	 *   SetFaceTints(NR, NG, NB, NA, HR, HG, HB, HA, PR, PG, PB, PA: Float)   Btn's current style with the Normal and
	 *                                       Disabled brushes tinted N, Hovered H and Pressed P, then
	 *                                       Btn.SetBackgroundColor(white): each state's tint is its own (SetMaterials'
	 *                                       one tint multiplies all of them). Lua calls it right after SetMaterials;
	 *                                       SetFocusLook saves and swaps the re-tinted style like any other
	 *   SetPressedColor(Use: Bool, R, G, B, A: Float)   UsePressedColor = Use, PressedTextColor = (R, G, B, A). With
	 *                                       Use, Btn.OnPressed draws the label and the icon in PressedTextColor and
	 *                                       Btn.OnReleased in HoverTextColor (focused or hovered) or NormalTextColor;
	 *                                       without it (the default) pressing changes no colour, as before
	 * UI design system story 2 (CAP-7; the defaults unchanged):
	 *   SetMaterialsBox(Normal, Hover, R, G, B, A, PadL, PadT, PadR, PadB, MinHeight, SizeX, SizeY, Margin: Float)
	 *                                       SetMaterials with both brushes the game's 9-slice Box (SizeX x SizeY, UV
	 *                                       Margin on every side), as the game draws M_NN_WornStrip and the selection
	 *   SetSounds(Pressed, Hovered: SoundBase)   PressedSound / HoveredSound = each as a SlateSound (None: silent), and
	 *                                       Btn's current style takes them; SetColors, SetMaterials and SetMaterialsBox
	 *                                       put them into every style they make (none until SetSounds: silent, as before)
	 * UI design system story 8 (CAP-1; the defaults unchanged). The first three read and write only their parameters, so
	 * core's Lua calls them on the class default object for the game's own buttons too (one code path for both):
	 *   StyleFlat(Target: Button, N/H/P/D: face RGBA, outline RGBA, outline width, foreground RGBA; Shift)   every state
	 *                                       a flat RoundedBox (radius 0) of its face and outline, each brush's image size
	 *                                       kept, the four foregrounds, PressedPadding = NormalPadding moved Shift down,
	 *                                       padding and sounds kept; Target.SetBackgroundColor(white)
	 *   CopyButtonStyle(From, To: Button)   To's style and background colour from From's (a restore from an archetype)
	 *   StyleCheckBox(Target: CheckBox, OffTexture, OnTexture, F, L, C colours)   a game check box in core's flat icons
	 *   CopyCheckBoxStyle(From, To: CheckBox)   To's style from From's (a restore from an archetype)
	 *   LabelUsesForeground(Label: TextBlock)   Label's colour is the foreground rule (its button's style colours it)
	 *   SetLabelForeground(On: Bool)        LabelForeground = On, FocusLook off; On: LabelUsesForeground(Label). While it is
	 *                                       on, the hover, press and focus events and SetContentColors, SetLabelLook and
	 *                                       SetFocusLook leave Label's colour alone (the icon still follows them)
	 * Lua draws it disabled at the theme's opacity (SetRenderOpacity on the widget), its icon included; story 8: a button
	 * drawn by StyleFlat or the game's strip shows its own disabled state instead.
	 */
	UWidgetBlueprint* BuildButton(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sButton"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		const FString ClickFn = Core + TEXT("_OnClicked");
		CheckNames({TEXT("SetLabel"), TEXT("SetEnabledState"), TEXT("SetColors"), TEXT("SetTag"), *ClickFn,
			TEXT("SetMaterials"), TEXT("SetLabelLook"), TEXT("SetIcon"), TEXT("ClearIcon"), TEXT("SetContentColors"), TEXT("SetFocusLook"), TEXT("SetIconBack"),
			TEXT("SetFaceTints"), TEXT("SetPressedColor"), TEXT("SetMaterialsBox"), TEXT("SetSounds"),
			TEXT("StyleFlat"), TEXT("CopyButtonStyle"), TEXT("LabelUsesForeground"), TEXT("SetLabelForeground"),
			TEXT("StyleCheckBox"), TEXT("CopyCheckBoxStyle")});

		UWidgetTree* T = WBP->WidgetTree;
		USizeBox* Box = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("Box"));
		Box->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Box->bIsVariable = true;
		T->RootWidget = Box;
		UButton* Btn = T->ConstructWidget<UButton>(UButton::StaticClass(), TEXT("Btn"));
		Btn->bIsVariable = true;
		USizeBoxSlot* BtnSlot = CastChecked<USizeBoxSlot>(Box->AddChild(Btn));
		BtnSlot->SetHorizontalAlignment(HAlign_Fill);
		BtnSlot->SetVerticalAlignment(VAlign_Fill);
		UTextBlock* Label = T->ConstructWidget<UTextBlock>(UTextBlock::StaticClass(), TEXT("Label"));
		Label->SetText(FText::GetEmpty());
		Label->SetColorAndOpacity(FSlateColor(FLinearColor::White));
		Label->SetShadowOffset(FVector2D(1.f, 1.f));
		Label->SetShadowColorAndOpacity(FLinearColor(0.f, 0.f, 0.f, 0.85f));
		FSlateFontInfo Font = Label->GetFont();
		Font.Size = 18;
		Label->SetFont(Font);
		Label->SetJustification(ETextJustify::Center);
		Label->SetVisibility(ESlateVisibility::HitTestInvisible);
		Label->bIsVariable = true;
		// Core story 24: the button's content is a row [icon box, gap, label], centred as the label alone was; with no
		// icon the icon box and the gap are collapsed (zero size), so a 0.7.0 button looks and measures the same.
		UHorizontalBox* Content = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("Content"));
		Content->SetVisibility(ESlateVisibility::HitTestInvisible);
		Content->bIsVariable = true;
		UButtonSlot* ContentSlot = CastChecked<UButtonSlot>(Btn->AddChild(Content));
		ContentSlot->SetPadding(FMargin(0.f));
		ContentSlot->SetHorizontalAlignment(HAlign_Center);
		ContentSlot->SetVerticalAlignment(VAlign_Center);
		USizeBox* IconBox = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("IconBox"));
		IconBox->SetVisibility(ESlateVisibility::Collapsed);
		IconBox->SetWidthOverride(24.f);
		IconBox->SetHeightOverride(24.f);
		IconBox->bIsVariable = true;
		// Core story 42: IconBox holds an Overlay [IconBack, Icon]: IconBack (a brush with no image draws a solid box in
		// its colour) fills the box behind the icon, collapsed until SetIconBack shows it; Icon on top, as before.
		UOverlay* IconStack = T->ConstructWidget<UOverlay>(UOverlay::StaticClass(), TEXT("IconStack"));
		IconStack->SetVisibility(ESlateVisibility::HitTestInvisible);
		USizeBoxSlot* StackSlot = CastChecked<USizeBoxSlot>(IconBox->AddChild(IconStack));
		StackSlot->SetHorizontalAlignment(HAlign_Fill);
		StackSlot->SetVerticalAlignment(VAlign_Fill);
		UImage* IconBack = T->ConstructWidget<UImage>(UImage::StaticClass(), TEXT("IconBack"));
		IconBack->SetVisibility(ESlateVisibility::Collapsed);
		IconBack->bIsVariable = true;
		UImage* Icon = T->ConstructWidget<UImage>(UImage::StaticClass(), TEXT("Icon"));
		Icon->SetVisibility(ESlateVisibility::HitTestInvisible);
		Icon->bIsVariable = true;
		for (UImage* Img : {IconBack, Icon})
		{
			UOverlaySlot* S = CastChecked<UOverlaySlot>(IconStack->AddChild(Img));
			S->SetHorizontalAlignment(HAlign_Fill);
			S->SetVerticalAlignment(VAlign_Fill);
		}
		USpacer* IconGap = T->ConstructWidget<USpacer>(USpacer::StaticClass(), TEXT("IconGap"));
		IconGap->SetSize(FVector2D(8.f, 1.f));
		IconGap->SetVisibility(ESlateVisibility::Collapsed);
		IconGap->bIsVariable = true;
		for (UWidget* W : {static_cast<UWidget*>(IconBox), static_cast<UWidget*>(IconGap), static_cast<UWidget*>(Label)})
		{
			UHorizontalBoxSlot* S = CastChecked<UHorizontalBoxSlot>(Content->AddChild(W));
			S->SetPadding(FMargin(0.f));
			S->SetHorizontalAlignment(HAlign_Center);
			S->SetVerticalAlignment(VAlign_Center);
		}
		WBP->OnVariableAdded(TEXT("Box"));
		WBP->OnVariableAdded(TEXT("Btn"));
		WBP->OnVariableAdded(TEXT("Content"));
		WBP->OnVariableAdded(TEXT("IconBox"));
		WBP->OnVariableAdded(TEXT("IconStack")); // every widget in the tree needs its GUID, variable or not
		WBP->OnVariableAdded(TEXT("IconBack"));
		WBP->OnVariableAdded(TEXT("Icon"));
		WBP->OnVariableAdded(TEXT("IconGap"));
		WBP->OnVariableAdded(TEXT("Label"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("ClickCount"), IntT(), TEXT("0"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("NormalTextColor"), LinearColorT(), WhiteColor);
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("HoverTextColor"), LinearColorT(), WhiteColor);
		// Core story 27: the focus look (SetFocusLook) and the style it replaced.
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("FocusLook"), BoolT(), TEXT("false"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("SavedStyle"), PinType(UEdGraphSchema_K2::PC_Struct, FButtonStyle::StaticStruct()));
		// UI design system story 1: the pressed content colour (SetPressedColor), off by default.
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("UsePressedColor"), BoolT(), TEXT("false"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("PressedTextColor"), LinearColorT(), WhiteColor);
		// UI design system story 2: the sounds SetSounds gave (none by default), kept by every later SetColors / SetMaterials.
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("PressedSound"), PinType(UEdGraphSchema_K2::PC_Struct, FSlateSound::StaticStruct()));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("HoveredSound"), PinType(UEdGraphSchema_K2::PC_Struct, FSlateSound::StaticStruct()));
		// UI design system story 8: the label takes its colour from Btn's style (SetLabelForeground), off by default.
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("LabelForeground"), BoolT(), TEXT("false"));

		// The functions need the compiled widget variables, so compile first.
		FFunc SetLabel = AddFunction(WBP, TEXT("SetLabel"), {{TEXT("NewLabel"), StrT()}}, {});
		FFunc SetEnabled = AddFunction(WBP, TEXT("SetEnabledState"), {{TEXT("Enabled"), BoolT()}}, {});
		FParams ColorsIn;
		for (const TCHAR* State : {TEXT("N"), TEXT("H"), TEXT("P")})
		{
			for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")})
			{
				ColorsIn.Add({FName(FString(State) + Ch), RealT()});
			}
		}
		ColorsIn.Add({TEXT("Padding"), RealT()});
		FFunc SetColors = AddFunction(WBP, TEXT("SetColors"), ColorsIn, {});
		FFunc SetTag = AddTag(WBP);
		FFunc OnClicked = AddFunction(WBP, FName(ClickFn), {}, {});
		FFunc SetMatsImage = AddFunction(WBP, TEXT("SetMaterials"), {{TEXT("Normal"), ObjT(UMaterialInterface::StaticClass())},
			{TEXT("Hover"), ObjT(UMaterialInterface::StaticClass())}, {TEXT("R"), RealT()}, {TEXT("G"), RealT()}, {TEXT("B"), RealT()},
			{TEXT("A"), RealT()}, {TEXT("PadL"), RealT()}, {TEXT("PadT"), RealT()}, {TEXT("PadR"), RealT()}, {TEXT("PadB"), RealT()},
			{TEXT("MinHeight"), RealT()}}, {});
		FParams LookIn = {{TEXT("Font"), ObjT(UObject::StaticClass())}, {TEXT("Size"), RealT()}};
		for (const TCHAR* State : {TEXT("N"), TEXT("H")})
		{
			for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")})
			{
				LookIn.Add({FName(FString(State) + Ch), RealT()});
			}
		}
		LookIn.Add({TEXT("ShadowA"), RealT()});
		FFunc SetLook = AddFunction(WBP, TEXT("SetLabelLook"), LookIn, {});
		FFunc SetIcon = AddFunction(WBP, TEXT("SetIcon"), {{TEXT("Texture"), ObjT(UObject::StaticClass())}, {TEXT("W"), RealT()}, {TEXT("H"), RealT()}}, {});
		FFunc ClearIcon = AddFunction(WBP, TEXT("ClearIcon"), {}, {});
		FParams ContentIn;
		for (const TCHAR* State : {TEXT("N"), TEXT("H")})
		{
			for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")})
			{
				ContentIn.Add({FName(FString(State) + Ch), RealT()});
			}
		}
		FFunc SetContent = AddFunction(WBP, TEXT("SetContentColors"), ContentIn, {});
		FFunc SetFocus = AddFunction(WBP, TEXT("SetFocusLook"), {{TEXT("Focused"), BoolT()}}, {});
		FFunc SetBack = AddFunction(WBP, TEXT("SetIconBack"), {{TEXT("Show"), BoolT()}, {TEXT("R"), RealT()}, {TEXT("G"), RealT()},
			{TEXT("B"), RealT()}, {TEXT("A"), RealT()}}, {});
		FParams TintsIn;
		for (const TCHAR* State : {TEXT("N"), TEXT("H"), TEXT("P")})
		{
			for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")}) TintsIn.Add({FName(FString(State) + Ch), RealT()});
		}
		FFunc SetTints = AddFunction(WBP, TEXT("SetFaceTints"), TintsIn, {});
		FFunc SetPressed = AddFunction(WBP, TEXT("SetPressedColor"), {{TEXT("Use"), BoolT()}, {TEXT("R"), RealT()}, {TEXT("G"), RealT()},
			{TEXT("B"), RealT()}, {TEXT("A"), RealT()}}, {});
		// UI design system story 2: SetMaterials with the game's 9-slice Box, and the click sounds.
		FFunc SetMatsBox = AddFunction(WBP, TEXT("SetMaterialsBox"), {{TEXT("Normal"), ObjT(UMaterialInterface::StaticClass())},
			{TEXT("Hover"), ObjT(UMaterialInterface::StaticClass())}, {TEXT("R"), RealT()}, {TEXT("G"), RealT()}, {TEXT("B"), RealT()},
			{TEXT("A"), RealT()}, {TEXT("PadL"), RealT()}, {TEXT("PadT"), RealT()}, {TEXT("PadR"), RealT()}, {TEXT("PadB"), RealT()},
			{TEXT("MinHeight"), RealT()}, {TEXT("SizeX"), RealT()}, {TEXT("SizeY"), RealT()}, {TEXT("Margin"), RealT()}}, {});
		FFunc SetSounds = AddFunction(WBP, TEXT("SetSounds"), {{TEXT("Pressed"), ObjT(USoundBase::StaticClass())},
			{TEXT("Hovered"), ObjT(USoundBase::StaticClass())}}, {});
		// UI design system story 8: the flat state styles, the archetype copy, the foreground label.
		FFunc StyleFlat = AddStyleFlat(WBP);
		FFunc CopyStyle = AddCopyButtonStyle(WBP);
		FFunc StyleCheck = AddStyleCheckBox(WBP);
		FFunc CopyCheck = AddCopyCheckBoxStyle(WBP);
		FFunc UsesFg = AddLabelUsesForeground(WBP);
		FFunc SetFg = AddFunction(WBP, TEXT("SetLabelForeground"), {{TEXT("On"), BoolT()}}, {});
		if (!Compile(WBP)) return nullptr;
		FillTag(WBP, SetTag);
		FillStyleFlat(WBP, StyleFlat);
		FillCopyButtonStyle(WBP, CopyStyle);
		FillStyleCheckBox(WBP, StyleCheck);
		FillCopyCheckBoxStyle(WBP, CopyCheck);
		FillLabelUsesForeground(WBP, UsesFg);
		{
			// SetLabelForeground(On): LabelForeground = On, FocusLook = false (a fresh style, as SetColors), then with On
			// LabelUsesForeground(Label).
			FGraph G(WBP, SetFg.G);
			UK2Node_VariableSet* SetLF = G.Set(TEXT("LabelForeground"));
			G.Link(SetFg.Entry, TEXT("On"), SetLF, TEXT("LabelForeground"));
			UK2Node_VariableSet* Unfocus = G.Set(TEXT("FocusLook"));
			G.Default(Unfocus, TEXT("FocusLook"), TEXT("false"));
			UK2Node_IfThenElse* Br = G.Branch();
			G.Link(SetFg.Entry, TEXT("On"), Br, UEdGraphSchema_K2::PN_Condition);
			UK2Node_CallFunction* Call = G.CallSelf(TEXT("LabelUsesForeground"));
			UK2Node_VariableGet* GetLabel = G.Get(TEXT("Label"));
			G.Link(GetLabel, TEXT("Label"), Call, TEXT("Label"));
			G.Chain({SetFg.Entry, SetLF, Unfocus, Br});
			G.Link(Br, UEdGraphSchema_K2::PN_Then, Call, PN_Exec);
		}
		{
			// UI design system story 2: SetSounds(Pressed, Hovered): PressedSound / HoveredSound = Make SlateSound of each
			// (None: no sound), then Btn's current style with those two sounds (SetColors and SetMaterials* keep them).
			FGraph G(WBP, SetSounds.G);
			UK2Node_VariableSet* SetP = G.Set(TEXT("PressedSound"));
			G.Link(SoundOf(G, G.Pin(SetSounds.Entry, TEXT("Pressed"))), G.Pin(SetP, TEXT("PressedSound")));
			UK2Node_VariableSet* SetH = G.Set(TEXT("HoveredSound"));
			G.Link(SoundOf(G, G.Pin(SetSounds.Entry, TEXT("Hovered"))), G.Pin(SetH, TEXT("HoveredSound")));
			UK2Node_VariableGet* GetP = G.Get(TEXT("PressedSound"));
			UK2Node_VariableGet* GetH = G.Get(TEXT("HoveredSound"));
			UK2Node_CallFunction* Restyle = RestyleButton(G, TEXT("Btn"), {
				{GET_MEMBER_NAME_CHECKED(FButtonStyle, PressedSlateSound), G.Pin(GetP, TEXT("PressedSound"))},
				{GET_MEMBER_NAME_CHECKED(FButtonStyle, HoveredSlateSound), G.Pin(GetH, TEXT("HoveredSound"))}});
			G.Chain({SetSounds.Entry, SetP, SetH, Restyle});
		}
		{
			// UI design system story 1: SetFaceTints(N, H, P): Btn's style re-tinted per state, its background colour white.
			FGraph G(WBP, SetTints.G);
			UK2Node_CallFunction* N = ColorFrom(G, SetTints.Entry, TEXT("N"));
			UK2Node_CallFunction* H = ColorFrom(G, SetTints.Entry, TEXT("H"));
			UK2Node_CallFunction* P = ColorFrom(G, SetTints.Entry, TEXT("P"));
			TPair<UK2Node_CallFunction*, UK2Node_CallFunction*> Calls = RetintButton(G, TEXT("Btn"), {
				{GET_MEMBER_NAME_CHECKED(FButtonStyle, Normal), G.Pin(N, PN_Ret)},
				{GET_MEMBER_NAME_CHECKED(FButtonStyle, Disabled), G.Pin(N, PN_Ret)},
				{GET_MEMBER_NAME_CHECKED(FButtonStyle, Hovered), G.Pin(H, PN_Ret)},
				{GET_MEMBER_NAME_CHECKED(FButtonStyle, Pressed), G.Pin(P, PN_Ret)}});
			G.Chain({SetTints.Entry, Calls.Key, Calls.Value});
		}
		{
			// UI design system story 1: SetPressedColor(Use, R, G, B, A): the two variables.
			FGraph G(WBP, SetPressed.G);
			UK2Node_VariableSet* SetUse = G.Set(TEXT("UsePressedColor"));
			G.Link(SetPressed.Entry, TEXT("Use"), SetUse, TEXT("UsePressedColor"));
			UK2Node_CallFunction* Make = ColorFrom(G, SetPressed.Entry, TEXT(""));
			UK2Node_VariableSet* SetC = G.Set(TEXT("PressedTextColor"));
			G.Link(Make, PN_Ret, SetC, TEXT("PressedTextColor"));
			G.Chain({SetPressed.Entry, SetUse, SetC});
		}
		{
			// Core story 42: SetIconBack(Show, R, G, B, A): IconBack's colour, then HitTestInvisible (Show) or Collapsed.
			FGraph G(WBP, SetBack.G);
			UK2Node_VariableGet* GetBack = G.Get(TEXT("IconBack"));
			UK2Node_CallFunction* Make = ColorFrom(G, SetBack.Entry, TEXT(""));
			UK2Node_CallFunction* SetC = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetColorAndOpacity));
			G.Link(GetBack, TEXT("IconBack"), SetC, PN_Self);
			G.Link(Make, PN_Ret, SetC, TEXT("InColorAndOpacity"));
			UK2Node_IfThenElse* Br = G.Branch();
			G.Link(SetBack.Entry, TEXT("Show"), Br, UEdGraphSchema_K2::PN_Condition);
			UK2Node_CallFunction* Show = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, SetVisibility));
			G.Link(GetBack, TEXT("IconBack"), Show, PN_Self);
			G.Default(Show, TEXT("InVisibility"), TEXT("HitTestInvisible"));
			UK2Node_CallFunction* Hide = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, SetVisibility));
			G.Link(GetBack, TEXT("IconBack"), Hide, PN_Self);
			G.Default(Hide, TEXT("InVisibility"), TEXT("Collapsed"));
			G.Chain({SetBack.Entry, SetC, Br});
			G.Link(Br, UEdGraphSchema_K2::PN_Then, Show, PN_Exec);
			G.Link(Br, UEdGraphSchema_K2::PN_Else, Hide, PN_Exec);
		}
		{
			// SetIcon(Texture, W, H): IconBox overrides, Icon's brush resource, IconBox shown (hit-test invisible).
			FGraph G(WBP, SetIcon.G);
			UK2Node_VariableGet* GetBox = G.Get(TEXT("IconBox"));
			UK2Node_CallFunction* SetW = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, SetWidthOverride));
			G.Link(GetBox, TEXT("IconBox"), SetW, PN_Self);
			G.Link(SetIcon.Entry, TEXT("W"), SetW, TEXT("InWidthOverride"));
			UK2Node_CallFunction* SetH = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, SetHeightOverride));
			G.Link(GetBox, TEXT("IconBox"), SetH, PN_Self);
			G.Link(SetIcon.Entry, TEXT("H"), SetH, TEXT("InHeightOverride"));
			UK2Node_VariableGet* GetIcon = G.Get(TEXT("Icon"));
			UK2Node_CallFunction* SetRes = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetBrushResourceObject));
			G.Link(GetIcon, TEXT("Icon"), SetRes, PN_Self);
			G.Link(SetIcon.Entry, TEXT("Texture"), SetRes, TEXT("ResourceObject"));
			UK2Node_CallFunction* Show = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, SetVisibility));
			G.Link(GetBox, TEXT("IconBox"), Show, PN_Self);
			G.Default(Show, TEXT("InVisibility"), TEXT("HitTestInvisible"));
			G.Chain({SetIcon.Entry, SetW, SetH, SetRes, Show});
		}
		{
			// ClearIcon(): IconBox collapsed, Icon's brush resource cleared.
			FGraph G(WBP, ClearIcon.G);
			UK2Node_VariableGet* GetBox = G.Get(TEXT("IconBox"));
			UK2Node_CallFunction* Hide = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, SetVisibility));
			G.Link(GetBox, TEXT("IconBox"), Hide, PN_Self);
			G.Default(Hide, TEXT("InVisibility"), TEXT("Collapsed"));
			UK2Node_VariableGet* GetIcon = G.Get(TEXT("Icon"));
			UK2Node_CallFunction* SetRes = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetBrushResourceObject));
			G.Link(GetIcon, TEXT("Icon"), SetRes, PN_Self);
			G.Chain({ClearIcon.Entry, Hide, SetRes});
		}
		{
			// SetContentColors(N, H): the two colour variables, then the Label and the Icon in N, or in H while the
			// button shows its hover face (UI design system story 29: content is chosen against the face it is drawn on).
			FGraph G(WBP, SetContent.G);
			UK2Node_CallFunction* N = ColorFrom(G, SetContent.Entry, TEXT("N"));
			UK2Node_CallFunction* H = ColorFrom(G, SetContent.Entry, TEXT("H"));
			UK2Node_VariableSet* SetN = G.Set(TEXT("NormalTextColor"));
			G.Link(N, PN_Ret, SetN, TEXT("NormalTextColor"));
			UK2Node_VariableSet* SetHv = G.Set(TEXT("HoverTextColor"));
			G.Link(H, PN_Ret, SetHv, TEXT("HoverTextColor"));
			// Core story 27: while the focus look is on, both are drawn in H. UI design system story 29: also while
			// the pointer is on Btn (the rule OnReleased uses), so a click that re-colours the content (a checkbox's
			// tick) doesn't draw the normal colour on the hover face until OnUnhovered.
			UK2Node_VariableGet* GetBtn = G.Get(TEXT("Btn"));
			UK2Node_CallFunction* Hov = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, IsHovered));
			G.Link(GetBtn, TEXT("Btn"), Hov, PN_Self);
			UK2Node_VariableGet* GetFL = G.Get(TEXT("FocusLook"));
			UK2Node_CallFunction* Or = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, BooleanOR));
			G.Link(Hov, PN_Ret, Or, TEXT("A"));
			G.Link(GetFL, TEXT("FocusLook"), Or, TEXT("B"));
			UK2Node_CallFunction* Pick = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, SelectColor));
			G.Link(H, PN_Ret, Pick, TEXT("A"));
			G.Link(N, PN_Ret, Pick, TEXT("B"));
			G.Link(Or, PN_Ret, Pick, TEXT("bPickA"));
			UK2Node_VariableGet* GetLabel = G.Get(TEXT("Label"));
			UK2Node_CallFunction* SetC = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetColorAndOpacity));
			G.Link(GetLabel, TEXT("Label"), SetC, PN_Self);
			G.Link(SlateColorOf(G, G.Pin(Pick, PN_Ret)), G.Pin(SetC, TEXT("InColorAndOpacity")));
			UK2Node_VariableGet* GetIcon = G.Get(TEXT("Icon"));
			UK2Node_CallFunction* SetI = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetColorAndOpacity));
			G.Link(GetIcon, TEXT("Icon"), SetI, PN_Self);
			G.Link(Pick, PN_Ret, SetI, TEXT("InColorAndOpacity"));
			G.Chain({SetContent.Entry, SetN, SetHv});
			GatedLabel(G, G.Pin(SetHv, PN_Then), SetC, SetI); // story 8: a foreground label keeps its colour
		}
		{
			FGraph G(WBP, SetLabel.G);
			UK2Node_VariableGet* GetLabel = G.Get(TEXT("Label"));
			UK2Node_CallFunction* ToText = G.Call(UKismetTextLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetTextLibrary, Conv_StringToText));
			G.Link(SetLabel.Entry, TEXT("NewLabel"), ToText, TEXT("InString"));
			UK2Node_CallFunction* Set = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetText));
			G.Link(GetLabel, TEXT("Label"), Set, PN_Self);
			G.Link(ToText, PN_Ret, Set, TEXT("InText"));
			G.Chain({SetLabel.Entry, Set});
		}
		{
			FGraph G(WBP, SetEnabled.G);
			UK2Node_VariableGet* GetBtn = G.Get(TEXT("Btn"));
			UK2Node_CallFunction* Set = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, SetIsEnabled));
			G.Link(GetBtn, TEXT("Btn"), Set, PN_Self);
			G.Link(SetEnabled.Entry, TEXT("Enabled"), Set, TEXT("bInIsEnabled"));
			G.Chain({SetEnabled.Entry, Set});
		}
		{
			// SetColors: Btn.SetStyle(Make ButtonStyle(Normal/Disabled = brush N, Hovered = brush H, Pressed = brush P,
			// NormalPadding = PressedPadding = Margin(Padding))), each brush Make SlateBrush(TintColor = Make SlateColor(
			// SpecifiedColor = MakeColor(r, g, b, a))): a solid box of that colour (a brush with no image draws one).
			FGraph G(WBP, SetColors.G);
			auto Brush = [&](const TCHAR* State) -> UEdGraphPin*
			{
				UK2Node_CallFunction* Make = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, MakeColor));
				for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")})
				{
					G.Link(SetColors.Entry, FName(FString(State) + Ch), Make, FName(Ch));
				}
				UK2Node_MakeStruct* Color = G.MakeStruct(FSlateColor::StaticStruct());
				G.Link(Make, PN_Ret, Color, FName(TEXT("SpecifiedColor")));
				UK2Node_MakeStruct* B = G.MakeStruct(FSlateBrush::StaticStruct());
				G.Link(G.OnlyOutput(Color), G.Pin(B, FName(TEXT("TintColor"))));
				return G.OnlyOutput(B);
			};
			UK2Node_MakeStruct* Style = G.MakeStruct(FButtonStyle::StaticStruct());
			UEdGraphPin* Normal = Brush(TEXT("N"));
			G.Link(Normal, G.Pin(Style, GET_MEMBER_NAME_CHECKED(FButtonStyle, Normal)));
			G.Link(Normal, G.Pin(Style, GET_MEMBER_NAME_CHECKED(FButtonStyle, Disabled)));
			G.Link(Brush(TEXT("H")), G.Pin(Style, GET_MEMBER_NAME_CHECKED(FButtonStyle, Hovered)));
			G.Link(Brush(TEXT("P")), G.Pin(Style, GET_MEMBER_NAME_CHECKED(FButtonStyle, Pressed)));
			UK2Node_MakeStruct* Margin = G.MakeStruct(FMargin::StaticStruct());
			for (const FName Side : {GET_MEMBER_NAME_CHECKED(FMargin, Left), GET_MEMBER_NAME_CHECKED(FMargin, Top),
			                         GET_MEMBER_NAME_CHECKED(FMargin, Right), GET_MEMBER_NAME_CHECKED(FMargin, Bottom)})
			{
				G.Link(SetColors.Entry, TEXT("Padding"), Margin, Side);
			}
			G.Link(G.OnlyOutput(Margin), G.Pin(Style, GET_MEMBER_NAME_CHECKED(FButtonStyle, NormalPadding)));
			G.Link(G.OnlyOutput(Margin), G.Pin(Style, GET_MEMBER_NAME_CHECKED(FButtonStyle, PressedPadding)));
			LinkSounds(G, Style);
			UK2Node_VariableGet* GetBtn = G.Get(TEXT("Btn"));
			UK2Node_CallFunction* Set = G.Call(UButton::StaticClass(), GET_FUNCTION_NAME_CHECKED(UButton, SetStyle));
			G.Link(GetBtn, TEXT("Btn"), Set, PN_Self);
			G.Link(G.OnlyOutput(Style), G.Pin(Set, TEXT("InStyle")));
			// Story 2: no tint and no minimum height, as before the game look existed.
			UK2Node_CallFunction* White = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, MakeColor));
			for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")}) G.Default(White, FName(Ch), TEXT("1.0"));
			UK2Node_CallFunction* Tint = G.Call(UButton::StaticClass(), GET_FUNCTION_NAME_CHECKED(UButton, SetBackgroundColor));
			G.Link(GetBtn, TEXT("Btn"), Tint, PN_Self);
			G.Link(White, PN_Ret, Tint, TEXT("InBackgroundColor"));
			UK2Node_VariableGet* GetBox = G.Get(TEXT("Box"));
			UK2Node_CallFunction* Min = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, SetMinDesiredHeight));
			G.Link(GetBox, TEXT("Box"), Min, PN_Self);
			G.Default(Min, TEXT("InMinDesiredHeight"), TEXT("0.0"));
			UK2Node_VariableSet* Unfocus = G.Set(TEXT("FocusLook"));
			G.Default(Unfocus, TEXT("FocusLook"), TEXT("false"));
			G.Chain({SetColors.Entry, Unfocus, Set, Tint, Min});
		}
		for (const bool bBox : {false, true})
		{
			// SetMaterials: Btn.SetStyle(Make ButtonStyle(Normal/Disabled = brush of Normal, Hovered/Pressed = brush of
			// Hover, both paddings Margin(L, T, R, B))), Btn.SetBackgroundColor(tint), Box.SetMinDesiredHeight(MinHeight).
			// UI design system story 2: SetMaterialsBox, the same with both brushes the game's 9-slice Box (SizeX x SizeY,
			// Margin); both keep the sounds SetSounds gave.
			const FFunc& SetMats = bBox ? SetMatsBox : SetMatsImage;
			FGraph G(WBP, SetMats.G);
			auto BrushOfPin = [&](const TCHAR* Pin) -> UEdGraphPin*
			{
				return bBox ? BoxBrushOf(G, G.Pin(SetMats.Entry, Pin), G.Pin(SetMats.Entry, TEXT("SizeX")), G.Pin(SetMats.Entry, TEXT("SizeY")),
					G.Pin(SetMats.Entry, TEXT("Margin"))) : MaterialBrushOf(G, G.Pin(SetMats.Entry, Pin));
			};
			UEdGraphPin* NormalBrush = BrushOfPin(TEXT("Normal"));
			UEdGraphPin* HoverBrush = BrushOfPin(TEXT("Hover"));
			UK2Node_MakeStruct* Style = G.MakeStruct(FButtonStyle::StaticStruct());
			LinkSounds(G, Style);
			G.Link(NormalBrush, G.Pin(Style, GET_MEMBER_NAME_CHECKED(FButtonStyle, Normal)));
			G.Link(NormalBrush, G.Pin(Style, GET_MEMBER_NAME_CHECKED(FButtonStyle, Disabled)));
			G.Link(HoverBrush, G.Pin(Style, GET_MEMBER_NAME_CHECKED(FButtonStyle, Hovered)));
			G.Link(HoverBrush, G.Pin(Style, GET_MEMBER_NAME_CHECKED(FButtonStyle, Pressed)));
			UK2Node_MakeStruct* Margin = G.MakeStruct(FMargin::StaticStruct());
			G.Link(SetMats.Entry, TEXT("PadL"), Margin, GET_MEMBER_NAME_CHECKED(FMargin, Left));
			G.Link(SetMats.Entry, TEXT("PadT"), Margin, GET_MEMBER_NAME_CHECKED(FMargin, Top));
			G.Link(SetMats.Entry, TEXT("PadR"), Margin, GET_MEMBER_NAME_CHECKED(FMargin, Right));
			G.Link(SetMats.Entry, TEXT("PadB"), Margin, GET_MEMBER_NAME_CHECKED(FMargin, Bottom));
			G.Link(G.OnlyOutput(Margin), G.Pin(Style, GET_MEMBER_NAME_CHECKED(FButtonStyle, NormalPadding)));
			G.Link(G.OnlyOutput(Margin), G.Pin(Style, GET_MEMBER_NAME_CHECKED(FButtonStyle, PressedPadding)));
			UK2Node_VariableGet* GetBtn = G.Get(TEXT("Btn"));
			UK2Node_CallFunction* Set = G.Call(UButton::StaticClass(), GET_FUNCTION_NAME_CHECKED(UButton, SetStyle));
			G.Link(GetBtn, TEXT("Btn"), Set, PN_Self);
			G.Link(G.OnlyOutput(Style), G.Pin(Set, TEXT("InStyle")));
			UK2Node_CallFunction* Make = ColorFrom(G, SetMats.Entry, TEXT(""));
			UK2Node_CallFunction* Tint = G.Call(UButton::StaticClass(), GET_FUNCTION_NAME_CHECKED(UButton, SetBackgroundColor));
			G.Link(GetBtn, TEXT("Btn"), Tint, PN_Self);
			G.Link(Make, PN_Ret, Tint, TEXT("InBackgroundColor"));
			UK2Node_VariableGet* GetBox = G.Get(TEXT("Box"));
			UK2Node_CallFunction* Min = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, SetMinDesiredHeight));
			G.Link(GetBox, TEXT("Box"), Min, PN_Self);
			G.Link(SetMats.Entry, TEXT("MinHeight"), Min, TEXT("InMinDesiredHeight"));
			UK2Node_VariableSet* Unfocus = G.Set(TEXT("FocusLook"));
			G.Default(Unfocus, TEXT("FocusLook"), TEXT("false"));
			G.Chain({SetMats.Entry, Unfocus, Set, Tint, Min});
		}
		{
			// SetLabelLook: the two colour variables, then the label's font, normal colour and shadow.
			FGraph G(WBP, SetLook.G);
			UK2Node_CallFunction* N = ColorFrom(G, SetLook.Entry, TEXT("N"));
			UK2Node_CallFunction* H = ColorFrom(G, SetLook.Entry, TEXT("H"));
			UK2Node_VariableSet* SetN = G.Set(TEXT("NormalTextColor"));
			G.Link(N, PN_Ret, SetN, TEXT("NormalTextColor"));
			UK2Node_VariableSet* SetH = G.Set(TEXT("HoverTextColor"));
			G.Link(H, PN_Ret, SetH, TEXT("HoverTextColor"));
			UK2Node_VariableGet* GetLabel = G.Get(TEXT("Label"));
			UEdGraphPin* Info = FontInfoOf(G, G.Pin(SetLook.Entry, TEXT("Font")), G.Pin(SetLook.Entry, TEXT("Size")));
			UK2Node_CallFunction* SetF = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetFont));
			G.Link(GetLabel, TEXT("Label"), SetF, PN_Self);
			G.Link(Info, G.Pin(SetF, TEXT("InFontInfo")));
			UK2Node_CallFunction* SetC = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetColorAndOpacity));
			G.Link(GetLabel, TEXT("Label"), SetC, PN_Self);
			G.Link(SlateColorOf(G, G.Pin(N, PN_Ret)), G.Pin(SetC, TEXT("InColorAndOpacity")));
			UK2Node_CallFunction* Shadow = ColorAlphaFrom(G, SetLook.Entry, TEXT("ShadowA"), TEXT("0.0"), TEXT("0.0"), TEXT("0.0"));
			UK2Node_CallFunction* SetS = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetShadowColorAndOpacity));
			G.Link(GetLabel, TEXT("Label"), SetS, PN_Self);
			G.Link(Shadow, PN_Ret, SetS, TEXT("InShadowColorAndOpacity"));
			// Core story 24: the icon takes the label's colour.
			UK2Node_VariableGet* GetIcon = G.Get(TEXT("Icon"));
			UK2Node_CallFunction* SetI = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetColorAndOpacity));
			G.Link(GetIcon, TEXT("Icon"), SetI, PN_Self);
			G.Link(N, PN_Ret, SetI, TEXT("InColorAndOpacity"));
			G.Chain({SetLook.Entry, SetN, SetH, SetF});
			GatedLabel(G, G.Pin(SetF, PN_Then), SetC, SetS); // story 8: a foreground label keeps its colour
			G.Link(SetS, PN_Then, SetI, PN_Exec);
		}
		{
			// Core story 27: SetFocusLook(Focused). Nothing when FocusLook already equals Focused. On: SavedStyle = Btn's
			// style, Btn's style with Normal = Hovered (the hovered brush while focused), label and icon in
			// HoverTextColor. Off: SavedStyle back, label and icon in NormalTextColor. Dimmed buttons have both colours
			// the disabled one, so they get the brush only.
			FGraph G(WBP, SetFocus.G);
			UK2Node_VariableGet* GetFL = G.Get(TEXT("FocusLook"));
			UK2Node_CallFunction* Same = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, EqualEqual_BoolBool));
			G.Link(SetFocus.Entry, TEXT("Focused"), Same, TEXT("A"));
			G.Link(GetFL, TEXT("FocusLook"), Same, TEXT("B"));
			UK2Node_IfThenElse* Skip = G.Branch();
			G.Link(Same, PN_Ret, Skip, UEdGraphSchema_K2::PN_Condition);
			UK2Node_VariableSet* SetFL = G.Set(TEXT("FocusLook"));
			G.Link(SetFocus.Entry, TEXT("Focused"), SetFL, TEXT("FocusLook"));
			UK2Node_IfThenElse* Which = G.Branch();
			G.Link(SetFocus.Entry, TEXT("Focused"), Which, UEdGraphSchema_K2::PN_Condition);
			UK2Node_VariableGet* GetBtn = G.Get(TEXT("Btn"));
			FGraphNodeCreator<UK2Node_VariableGet> GC(*G.G);
			UK2Node_VariableGet* GetStyle = GC.CreateNode(false);
			GetStyle->VariableReference.SetExternalMember(TEXT("WidgetStyle"), UButton::StaticClass());
			G.Place(GetStyle);
			GC.Finalize();
			G.Link(GetBtn, TEXT("Btn"), GetStyle, PN_Self);
			UK2Node_VariableSet* Save = G.Set(TEXT("SavedStyle"));
			G.Link(GetStyle, TEXT("WidgetStyle"), Save, TEXT("SavedStyle"));
			UK2Node_VariableGet* GetSaved = G.Get(TEXT("SavedStyle"));
			UEdGraphPin* Swapped = CopyStructWith(G, FButtonStyle::StaticStruct(), G.Pin(GetSaved, TEXT("SavedStyle")),
				{{GET_MEMBER_NAME_CHECKED(FButtonStyle, Normal), GET_MEMBER_NAME_CHECKED(FButtonStyle, Hovered)}});
			UK2Node_CallFunction* SetOn = G.Call(UButton::StaticClass(), GET_FUNCTION_NAME_CHECKED(UButton, SetStyle));
			G.Link(GetBtn, TEXT("Btn"), SetOn, PN_Self);
			G.Link(Swapped, G.Pin(SetOn, TEXT("InStyle")));
			UK2Node_CallFunction* SetOff = G.Call(UButton::StaticClass(), GET_FUNCTION_NAME_CHECKED(UButton, SetStyle));
			G.Link(GetBtn, TEXT("Btn"), SetOff, PN_Self);
			G.Link(GetSaved, TEXT("SavedStyle"), SetOff, TEXT("InStyle"));
			UK2Node_VariableGet* GetN = G.Get(TEXT("NormalTextColor"));
			UK2Node_VariableGet* GetH = G.Get(TEXT("HoverTextColor"));
			UK2Node_CallFunction* Pick = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, SelectColor));
			G.Link(GetH, TEXT("HoverTextColor"), Pick, TEXT("A"));
			G.Link(GetN, TEXT("NormalTextColor"), Pick, TEXT("B"));
			G.Link(SetFocus.Entry, TEXT("Focused"), Pick, TEXT("bPickA"));
			UK2Node_VariableGet* GetLabel = G.Get(TEXT("Label"));
			UK2Node_CallFunction* SetC = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetColorAndOpacity));
			G.Link(GetLabel, TEXT("Label"), SetC, PN_Self);
			G.Link(SlateColorOf(G, G.Pin(Pick, PN_Ret)), G.Pin(SetC, TEXT("InColorAndOpacity")));
			UK2Node_VariableGet* GetIcon = G.Get(TEXT("Icon"));
			UK2Node_CallFunction* SetI = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetColorAndOpacity));
			G.Link(GetIcon, TEXT("Icon"), SetI, PN_Self);
			G.Link(Pick, PN_Ret, SetI, TEXT("InColorAndOpacity"));
			G.Link(SetFocus.Entry, PN_Then, Skip, PN_Exec);
			G.Link(Skip, UEdGraphSchema_K2::PN_Else, SetFL, PN_Exec);
			G.Link(SetFL, PN_Then, Which, PN_Exec);
			G.Link(Which, UEdGraphSchema_K2::PN_Then, Save, PN_Exec);
			G.Link(Save, PN_Then, SetOn, PN_Exec);
			G.Link(Which, UEdGraphSchema_K2::PN_Else, SetOff, PN_Exec);
			// story 8: a foreground label keeps its colour (both style paths join at the gate)
			UK2Node_IfThenElse* Gate = GatedLabel(G, G.Pin(SetOn, PN_Then), SetC, SetI);
			G.Link(SetOff, PN_Then, Gate, PN_Exec);
		}
		{
			// <Core>_OnClicked(): ClickCount = ClickCount + 1.
			FGraph G(WBP, OnClicked.G);
			UK2Node_VariableGet* GetCount = G.Get(TEXT("ClickCount"));
			UK2Node_CallFunction* Add = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Add_IntInt));
			G.Link(GetCount, TEXT("ClickCount"), Add, TEXT("A"));
			G.Default(Add, TEXT("B"), TEXT("1"));
			UK2Node_VariableSet* SetCount = G.Set(TEXT("ClickCount"));
			G.Link(Add, PN_Ret, SetCount, TEXT("ClickCount"));
			G.Chain({OnClicked.Entry, SetCount});
		}
		{
			// Event graph: Btn.OnClicked -> <Core>_OnClicked(), nothing else.
			UEdGraph* EG = FBlueprintEditorUtils::FindEventGraph(WBP);
			ClearGraph(WBP, EG);
			FGraph G(WBP, EG);
			FObjectProperty* BtnProp = FindFProperty<FObjectProperty>(WBP->SkeletonGeneratedClass, TEXT("Btn"));
			FMulticastDelegateProperty* Delegate = FindFProperty<FMulticastDelegateProperty>(UButton::StaticClass(), TEXT("OnClicked"));
			check(BtnProp && Delegate);
			FGraphNodeCreator<UK2Node_ComponentBoundEvent> C(*EG);
			UK2Node_ComponentBoundEvent* Bound = C.CreateNode(false);
			Bound->InitializeComponentBoundEventParams(BtnProp, Delegate);
			G.Place(Bound);
			C.Finalize();
			UK2Node_CallFunction* Call = G.CallSelf(FName(ClickFn));
			G.Chain({Bound, Call});
			// Story 2: Btn.OnHovered / OnUnhovered -> the label's colour from HoverTextColor / NormalTextColor.
			const TPair<const TCHAR*, const TCHAR*> Hovers[] = {{TEXT("OnHovered"), TEXT("HoverTextColor")}, {TEXT("OnUnhovered"), TEXT("NormalTextColor")}};
			for (const TPair<const TCHAR*, const TCHAR*>& E : Hovers)
			{
				FMulticastDelegateProperty* HoverDelegate = FindFProperty<FMulticastDelegateProperty>(UButton::StaticClass(), E.Key);
				check(HoverDelegate);
				FGraphNodeCreator<UK2Node_ComponentBoundEvent> HC(*EG);
				UK2Node_ComponentBoundEvent* HoverBound = HC.CreateNode(false);
				HoverBound->InitializeComponentBoundEventParams(BtnProp, HoverDelegate);
				G.Place(HoverBound);
				HC.Finalize();
				UK2Node_VariableGet* GetColor = G.Get(E.Value);
				// Core story 27: unhovered while focused, the label stays in the hover colour.
				UK2Node_VariableGet* GetHover = G.Get(TEXT("HoverTextColor"));
				UK2Node_VariableGet* GetFL = G.Get(TEXT("FocusLook"));
				UK2Node_CallFunction* Pick = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, SelectColor));
				G.Link(GetHover, TEXT("HoverTextColor"), Pick, TEXT("A"));
				G.Link(GetColor, E.Value, Pick, TEXT("B"));
				G.Link(GetFL, TEXT("FocusLook"), Pick, TEXT("bPickA"));
				UK2Node_VariableGet* GetLabel = G.Get(TEXT("Label"));
				UK2Node_CallFunction* SetC = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetColorAndOpacity));
				G.Link(GetLabel, TEXT("Label"), SetC, PN_Self);
				G.Link(SlateColorOf(G, G.Pin(Pick, PN_Ret)), G.Pin(SetC, TEXT("InColorAndOpacity")));
				// Core story 24: the icon follows the label (dimmed: both colours are the disabled one, no change).
				UK2Node_VariableGet* GetIcon = G.Get(TEXT("Icon"));
				UK2Node_CallFunction* SetI = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetColorAndOpacity));
				G.Link(GetIcon, TEXT("Icon"), SetI, PN_Self);
				G.Link(Pick, PN_Ret, SetI, TEXT("InColorAndOpacity"));
				GatedLabel(G, G.Pin(HoverBound, PN_Then), SetC, SetI); // story 8: a foreground label keeps its colour
			}
			// UI design system story 1: with UsePressedColor, Btn.OnPressed draws the label and the icon in
			// PressedTextColor; Btn.OnReleased in HoverTextColor when focused or hovered, else NormalTextColor.
			for (const bool bPress : {true, false})
			{
				FMulticastDelegateProperty* PressDelegate = FindFProperty<FMulticastDelegateProperty>(UButton::StaticClass(),
					bPress ? TEXT("OnPressed") : TEXT("OnReleased"));
				check(PressDelegate);
				FGraphNodeCreator<UK2Node_ComponentBoundEvent> PC(*EG);
				UK2Node_ComponentBoundEvent* Ev = PC.CreateNode(false);
				Ev->InitializeComponentBoundEventParams(BtnProp, PressDelegate);
				G.Place(Ev);
				PC.Finalize();
				UK2Node_VariableGet* GetUse = G.Get(TEXT("UsePressedColor"));
				UK2Node_IfThenElse* Br = G.Branch();
				G.Link(GetUse, TEXT("UsePressedColor"), Br, UEdGraphSchema_K2::PN_Condition);
				UEdGraphPin* Color = nullptr;
				if (bPress)
				{
					Color = G.Pin(G.Get(TEXT("PressedTextColor")), TEXT("PressedTextColor"));
				}
				else
				{
					UK2Node_VariableGet* GetBtn = G.Get(TEXT("Btn"));
					UK2Node_CallFunction* Hov = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, IsHovered));
					G.Link(GetBtn, TEXT("Btn"), Hov, PN_Self);
					UK2Node_VariableGet* GetFL = G.Get(TEXT("FocusLook"));
					UK2Node_CallFunction* Or = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, BooleanOR));
					G.Link(Hov, PN_Ret, Or, TEXT("A"));
					G.Link(GetFL, TEXT("FocusLook"), Or, TEXT("B"));
					UK2Node_VariableGet* GetH = G.Get(TEXT("HoverTextColor"));
					UK2Node_VariableGet* GetN = G.Get(TEXT("NormalTextColor"));
					UK2Node_CallFunction* Pick = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, SelectColor));
					G.Link(GetH, TEXT("HoverTextColor"), Pick, TEXT("A"));
					G.Link(GetN, TEXT("NormalTextColor"), Pick, TEXT("B"));
					G.Link(Or, PN_Ret, Pick, TEXT("bPickA"));
					Color = G.Pin(Pick, PN_Ret);
				}
				UK2Node_VariableGet* GetLabel = G.Get(TEXT("Label"));
				UK2Node_CallFunction* SetC = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetColorAndOpacity));
				G.Link(GetLabel, TEXT("Label"), SetC, PN_Self);
				G.Link(SlateColorOf(G, Color), G.Pin(SetC, TEXT("InColorAndOpacity")));
				UK2Node_VariableGet* GetIcon = G.Get(TEXT("Icon"));
				UK2Node_CallFunction* SetI = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetColorAndOpacity));
				G.Link(GetIcon, TEXT("Icon"), SetI, PN_Self);
				G.Link(Color, G.Pin(SetI, TEXT("InColorAndOpacity")));
				G.Link(Ev, PN_Then, Br, PN_Exec);
				GatedLabel(G, G.Pin(Br, UEdGraphSchema_K2::PN_Then), SetC, SetI); // story 8: a foreground label keeps its colour
			}
		}

		if (!Compile(WBP) || !Save(WBP)) return nullptr;
		return WBP;
	}

	/** UI design system story 2 (G1): SetScrollLook's parameters (T, N, H, D, O as R/G/B/A each, Size, Thickness, SlotA). */
	FFunc AddScrollLook(UBlueprint* BP)
	{
		FParams ScrollIn;
		for (const TCHAR* Part : {TEXT("T"), TEXT("N"), TEXT("H"), TEXT("D"), TEXT("O")})
		{
			for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")}) ScrollIn.Add({FName(FString(Part) + Ch), RealT()});
		}
		ScrollIn.Add({TEXT("Size"), RealT()});
		ScrollIn.Add({TEXT("Thickness"), RealT()});
		ScrollIn.Add({TEXT("SlotA"), RealT()});
		return AddFunction(BP, TEXT("SetScrollLook"), ScrollIn, {});
	}
	/** SetScrollLook's graph on the ScrollBox variable ScrollVar (the list's Scroll; UI design system story 3: a panel's Body). */
	void FillScrollLook(UWidgetBlueprint* WBP, const FFunc& SetScroll, FName ScrollVar)
	{
		// UI design system story 2 (G1): SetScrollLook(T, N, H, D, O: RGBA, Size, Thickness, SlotA). Scroll's
		// WidgetBarStyle with its vertical and horizontal background (the track) a RoundedBox of Size x Size in T, the
		// normal, hovered and dragged thumbs RoundedBoxes in N, H and D, all with outline colour O and FixedRadius
		// (outline width unset, as the game's), the four track end images (UMG's default) tinted (1, 1, 1, SlotA);
		// then Scroll.SetScrollbarThickness((Thickness, Thickness)), which sizes the thumb. The style is written
		// straight into the property (Slate's scroll bar draws from it), as CopySliderStyle does.
		FGraph G(WBP, SetScroll.G);
		UK2Node_VariableGet* GetScroll = G.Get(ScrollVar);
		FGraphNodeCreator<UK2Node_VariableGet> GC(*G.G);
		UK2Node_VariableGet* GetStyle = GC.CreateNode(false);
		GetStyle->VariableReference.SetExternalMember(TEXT("WidgetBarStyle"), UScrollBox::StaticClass());
		G.Place(GetStyle);
		GC.Finalize();
		G.Link(GetScroll, ScrollVar, GetStyle, PN_Self);
		UK2Node_BreakStruct* Br = BreakOf(G, FScrollBarStyle::StaticStruct(), G.Pin(GetStyle, TEXT("WidgetBarStyle")));
		UK2Node_MakeStruct* Outline = G.MakeStruct(FSlateBrushOutlineSettings::StaticStruct());
		G.Link(SlateColorOf(G, G.Pin(ColorFrom(G, SetScroll.Entry, TEXT("O")), PN_Ret)),
			G.Pin(Outline, GET_MEMBER_NAME_CHECKED(FSlateBrushOutlineSettings, Color)));
		G.Default(Outline, GET_MEMBER_NAME_CHECKED(FSlateBrushOutlineSettings, RoundingType), TEXT("FixedRadius"));
		UEdGraphPin* Size = Vec2Of(G, G.Pin(SetScroll.Entry, TEXT("Size")), G.Pin(SetScroll.Entry, TEXT("Size")));
		auto Rounded = [&](const TCHAR* Prefix) -> UEdGraphPin*
		{
			return BrushOf(G, {{GET_MEMBER_NAME_CHECKED(FSlateBrush, ImageSize), Size},
				{GET_MEMBER_NAME_CHECKED(FSlateBrush, TintColor), SlateColorOf(G, G.Pin(ColorFrom(G, SetScroll.Entry, Prefix), PN_Ret))},
				{GET_MEMBER_NAME_CHECKED(FSlateBrush, OutlineSettings), G.OnlyOutput(Outline)}},
				{{GET_MEMBER_NAME_CHECKED(FSlateBrush, DrawAs), TEXT("RoundedBox")}});
		};
		UEdGraphPin* Track = Rounded(TEXT("T"));
		UK2Node_CallFunction* SlotTint = ColorAlphaFrom(G, SetScroll.Entry, TEXT("SlotA"), TEXT("1.0"), TEXT("1.0"), TEXT("1.0"));
		auto SlotImage = [&](FName Member) { return BrushTinted(G, Br->FindPinChecked(Member, EGPD_Output), G.Pin(SlotTint, PN_Ret)); };
		UEdGraphPin* Style = MakeFromBreak(G, FScrollBarStyle::StaticStruct(), Br, {
			{GET_MEMBER_NAME_CHECKED(FScrollBarStyle, VerticalBackgroundImage), Track},
			{GET_MEMBER_NAME_CHECKED(FScrollBarStyle, HorizontalBackgroundImage), Track},
			{GET_MEMBER_NAME_CHECKED(FScrollBarStyle, NormalThumbImage), Rounded(TEXT("N"))},
			{GET_MEMBER_NAME_CHECKED(FScrollBarStyle, HoveredThumbImage), Rounded(TEXT("H"))},
			{GET_MEMBER_NAME_CHECKED(FScrollBarStyle, DraggedThumbImage), Rounded(TEXT("D"))},
			{GET_MEMBER_NAME_CHECKED(FScrollBarStyle, VerticalTopSlotImage), SlotImage(GET_MEMBER_NAME_CHECKED(FScrollBarStyle, VerticalTopSlotImage))},
			{GET_MEMBER_NAME_CHECKED(FScrollBarStyle, VerticalBottomSlotImage), SlotImage(GET_MEMBER_NAME_CHECKED(FScrollBarStyle, VerticalBottomSlotImage))},
			{GET_MEMBER_NAME_CHECKED(FScrollBarStyle, HorizontalTopSlotImage), SlotImage(GET_MEMBER_NAME_CHECKED(FScrollBarStyle, HorizontalTopSlotImage))},
			{GET_MEMBER_NAME_CHECKED(FScrollBarStyle, HorizontalBottomSlotImage), SlotImage(GET_MEMBER_NAME_CHECKED(FScrollBarStyle, HorizontalBottomSlotImage))}});
		FGraphNodeCreator<UK2Node_VariableSet> SC(*G.G);
		UK2Node_VariableSet* SetStyle = SC.CreateNode(false);
		SetStyle->VariableReference.SetExternalMember(TEXT("WidgetBarStyle"), UScrollBox::StaticClass());
		G.Place(SetStyle);
		SC.Finalize();
		G.Link(GetScroll, ScrollVar, SetStyle, PN_Self);
		G.Link(Style, G.Pin(SetStyle, TEXT("WidgetBarStyle")));
		UK2Node_CallFunction* Thick = G.Call(UScrollBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(UScrollBox, SetScrollbarThickness));
		G.Link(GetScroll, ScrollVar, Thick, PN_Self);
		G.Link(Vec2Of(G, G.Pin(SetScroll.Entry, TEXT("Thickness")), G.Pin(SetScroll.Entry, TEXT("Thickness"))), G.Pin(Thick, TEXT("NewScrollbarThickness")));
		G.Chain({SetScroll.Entry, SetStyle, Thick});
	}

	/**
	 * WBP_<Core>List (story 2, Mod Manager v1): SizeBox "Box" -> Border "Background" -> ScrollBox "Scroll" -> VerticalBox
	 * "VBox". Lua puts the list's children into VBox (in its order, rebuilt like a panel's); the ScrollBox is Visible so
	 * the mouse wheel reaches it, every other container self-hit-test-invisible. Functions:
	 *   SetBackground(R, G, B, A), SetBackgroundPadding(Padding)                as on the text widget
	 *   SetBackgroundMaterial(Material, R, G, B, A, Padding), SetBackgroundSolid() as on the text widget
	 *   SetTag(NewTag: String)                                                  CoreTag = NewTag
	 *   SetListSize(W, H: Float)                                                Box width and height overrides
	 *   SetScrollLook(TR..TA, NR..NA, HR..HA, DR..DA, OR..OA, Size, Thickness, SlotA: Float)   UI design system story 2
	 *                                       (G1): Scroll's bar style (the track and the thumbs as RoundedBoxes, the
	 *                                       outline colour, the track's end images' alpha) and thumb thickness; until it
	 *                                       is called the list draws UMG's default scrollbar, as before
	 * Core story 38 (drag to reorder): Background holds an Overlay "Layer" -> [Scroll, Image "Line"]. Line is the
	 * insertion line (HitTestInvisible, Collapsed until Lua shows it; top-aligned, the list's width, 2 units high; Lua
	 * sets its colour and moves it by its Overlay slot's top padding). OnDrop (override): DropOp = Operation, DropLeft =
	 * (the effecting button is the left mouse button), <Core>_OnDrop() (DropCount += 1; each dependent's Lua post-hooks
	 * it), then true (the drop is handled: the source row gets no OnDragCancelled; Lua cancels a drop it refuses).
	 */
	UWidgetBlueprint* BuildList(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sList"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		const FString DropFn = Core + TEXT("_OnDrop");
		CheckNames({TEXT("SetBackground"), TEXT("SetBackgroundPadding"), TEXT("SetBackgroundMaterial"), TEXT("SetBackgroundSolid"), TEXT("SetBackgroundBox"), TEXT("SetScrollLook"),
			TEXT("SetTag"), TEXT("SetListSize"), *DropFn});

		UWidgetTree* T = WBP->WidgetTree;
		USizeBox* Box = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("Box"));
		Box->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Box->bIsVariable = true;
		T->RootWidget = Box;
		UBorder* Background = RootBackground(T);
		USizeBoxSlot* BgSlot = CastChecked<USizeBoxSlot>(Box->AddChild(Background));
		BgSlot->SetHorizontalAlignment(HAlign_Fill);
		BgSlot->SetVerticalAlignment(VAlign_Fill);
		// Core story 38: an Overlay between Background and Scroll, so the insertion line can sit over the rows.
		UOverlay* Layer = T->ConstructWidget<UOverlay>(UOverlay::StaticClass(), TEXT("Layer"));
		Layer->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Layer->bIsVariable = true;
		UBorderSlot* LayerSlot = CastChecked<UBorderSlot>(Background->AddChild(Layer));
		LayerSlot->SetPadding(FMargin(0.f));
		LayerSlot->SetHorizontalAlignment(HAlign_Fill);
		LayerSlot->SetVerticalAlignment(VAlign_Fill);
		UScrollBox* Scroll = T->ConstructWidget<UScrollBox>(UScrollBox::StaticClass(), TEXT("Scroll"));
		Scroll->SetVisibility(ESlateVisibility::Visible);
		Scroll->SetOrientation(Orient_Vertical);
		Scroll->bIsVariable = true;
		UOverlaySlot* ScrollSlot = CastChecked<UOverlaySlot>(Layer->AddChild(Scroll));
		ScrollSlot->SetPadding(FMargin(0.f));
		ScrollSlot->SetHorizontalAlignment(HAlign_Fill);
		ScrollSlot->SetVerticalAlignment(VAlign_Fill);
		UVerticalBox* VBox = T->ConstructWidget<UVerticalBox>(UVerticalBox::StaticClass(), TEXT("VBox"));
		VBox->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		VBox->bIsVariable = true;
		Scroll->AddChild(VBox);
		UImage* Line = T->ConstructWidget<UImage>(UImage::StaticClass(), TEXT("Line"));
		{
			FSlateBrush LineBrush;
			LineBrush.TintColor = FSlateColor(FLinearColor::White);
			LineBrush.ImageSize = FVector2D(2.f, 2.f);
			Line->SetBrush(LineBrush);
		}
		Line->SetVisibility(ESlateVisibility::Collapsed);
		Line->bIsVariable = true;
		UOverlaySlot* LineSlot = CastChecked<UOverlaySlot>(Layer->AddChild(Line));
		LineSlot->SetPadding(FMargin(0.f));
		LineSlot->SetHorizontalAlignment(HAlign_Fill);
		LineSlot->SetVerticalAlignment(VAlign_Top);
		for (const TCHAR* W : {TEXT("Box"), TEXT("Background"), TEXT("Layer"), TEXT("Scroll"), TEXT("VBox"), TEXT("Line")}) WBP->OnVariableAdded(W);
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("DropOp"), ObjT(UDragDropOperation::StaticClass()), TEXT(""));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("DropLeft"), BoolT(), TEXT("false"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("DropCount"), IntT(), TEXT("0"));

		FFunc SetBg = AddSetBackground(WBP);
		FFunc SetPad = AddFunction(WBP, TEXT("SetBackgroundPadding"), {{TEXT("Padding"), RealT()}}, {});
		FFunc SetTag = AddTag(WBP);
		FMaterialFns Mat = AddBackgroundMaterial(WBP);
		FFunc SetSize = AddFunction(WBP, TEXT("SetListSize"), {{TEXT("W"), RealT()}, {TEXT("H"), RealT()}}, {});
		FFunc OnDrop = AddFunction(WBP, FName(DropFn), {}, {});
		FFunc SetScroll = AddScrollLook(WBP);
		if (!Compile(WBP)) return nullptr;
		FillBackground(WBP, SetBg, SetPad);
		FillTag(WBP, SetTag);
		FillBackgroundMaterial(WBP, Mat);
		FillCounter(WBP, OnDrop, TEXT("DropCount"));
		FillScrollLook(WBP, SetScroll, TEXT("Scroll"));
		{
			FGraph G(WBP, SetSize.G);
			UK2Node_VariableGet* GetBox = G.Get(TEXT("Box"));
			UK2Node_CallFunction* SetW = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, SetWidthOverride));
			G.Link(GetBox, TEXT("Box"), SetW, PN_Self);
			G.Link(SetSize.Entry, TEXT("W"), SetW, TEXT("InWidthOverride"));
			UK2Node_CallFunction* SetH = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, SetHeightOverride));
			G.Link(GetBox, TEXT("Box"), SetH, PN_Self);
			G.Link(SetSize.Entry, TEXT("H"), SetH, TEXT("InHeightOverride"));
			G.Chain({SetSize.Entry, SetW, SetH});
		}
		{
			// Core story 38: OnDrop -> DropOp, DropLeft, <Core>_OnDrop(), true.
			UEdGraph* Gr = nullptr;
			UK2Node_FunctionEntry* Entry = nullptr;
			UK2Node_FunctionResult* Res = nullptr;
			if (!OverrideGraph(WBP, TEXT("OnDrop"), Gr, Entry, Res)) return nullptr;
			FGraph G(WBP, Gr);
			G.X = 400;
			UK2Node_VariableSet* SetOp = G.Set(TEXT("DropOp"));
			G.Link(Entry, TEXT("Operation"), SetOp, TEXT("DropOp"));
			UK2Node_CallFunction* Btn = G.Call(UKismetInputLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetInputLibrary, PointerEvent_GetEffectingButton));
			G.Link(G.Pin(Entry, TEXT("PointerEvent")), G.Pin(Btn, TEXT("Input")));
			UK2Node_CallFunction* Left = KeyIs(G, G.Pin(Btn, PN_Ret), EKeys::LeftMouseButton);
			UK2Node_VariableSet* SetLeft = G.Set(TEXT("DropLeft"));
			G.Link(Left, PN_Ret, SetLeft, TEXT("DropLeft"));
			UK2Node_CallFunction* Call = G.CallSelf(FName(DropFn));
			G.Place(Res);
			G.Default(Res, PN_Ret, TEXT("true"));
			G.Chain({Entry, SetOp, SetLeft, Call, Res});
		}
		if (!Compile(WBP)) return nullptr;
		const bool bOwnDrop = WBP->GeneratedClass->FindFunctionByName(TEXT("OnDrop"), EIncludeSuperFlag::ExcludeSuper) != nullptr;
		const bool bOwnDropFn = WBP->GeneratedClass->FindFunctionByName(FName(DropFn), EIncludeSuperFlag::ExcludeSuper) != nullptr;
		UE_LOG(LogCoreGen, Display, TEXT("LIST %s OnDrop override=%s %s=%s"), *WBP->GetPathName(), bOwnDrop ? TEXT("true") : TEXT("false"),
			*DropFn, bOwnDropFn ? TEXT("true") : TEXT("false"));
		if (!bOwnDrop || !bOwnDropFn) { UE_LOG(LogCoreGen, Error, TEXT("LIST: the OnDrop override or %s did not compile into the class"), *DropFn); return nullptr; }
		if (!Save(WBP)) return nullptr;
		return WBP;
	}

	/**
	 * WBP_<Core>Row (story 2): Border "Background" -> HorizontalBox "HBox". Lua puts the row's children into HBox (Fill
	 * slots with a weight line up as columns, Auto otherwise). HBox is self-hit-test-invisible; Background is Visible
	 * (core story 36: OnMouseEnter fires only on widgets in the hit path, and a Border answers no click or wheel, so those
	 * still reach the controls and the list). Functions:
	 *   SetBackground(R, G, B, A), SetBackgroundPadding(Padding)                as on the text widget
	 *   SetBackgroundMaterial(Material, R, G, B, A, Padding), SetBackgroundSolid() as on the text widget
	 *   SetTag(NewTag: String)                                                  CoreTag = NewTag
	 *   <Core>_OnHover()                                                        HoverCount += 1; the OnMouseEnter
	 *                                                                           override calls it (core story 36: the
	 *                                                                           focus band follows the mouse)
	 * The row's event graph is CoreGen's: it is cleared and holds only that OnMouseEnter override (core story 36) and
	 * OnDragCancelled (core story 38).
	 * Core story 38 (drag to reorder): Bool Draggable (Lua sets it on movable rows of a reorderable list in the top
	 * window), DragOp (a DragDropOperation) and DragOk.
	 *   OnMouseButtonDown (override)       Draggable and the left button: DetectDragIfPressed(event, self, left button)
	 *                                       (Slate's dead zone), else Unhandled (a press on a control stays the control's:
	 *                                       it handles the press before the row sees it)
	 *   OnDragDetected (override)          DragOp = a new DragDropOperation, DragOk = false, <Core>_OnDragStart() (DragCount
	 *                                       += 1; Lua's post-hook sets the drag visual and DragOk), then Operation = DragOk ?
	 *                                       DragOp : None
	 *   OnDragCancelled (event)            <Core>_OnDragCancel() (DragCancelCount += 1): the drop landed nowhere, or
	 *                                       Escape
	 * Core story 59 (core 0.37.0): the marker column. Background now holds HorizontalBox "Outer" -> [Button "MarkBtn"
	 * (no face, not focusable, collapsed: Lua shows it on a row made with marker = true) -> SizeBox "MarkBox" (16 wide)
	 * -> Image "Dot" (Icons/T_Dot at 8 x 8, centred, hidden: Lua shows it and tints it), HBox (fills the rest)]. HBox
	 * keeps its name and its children; a game-style row's parts stay in HBox, so the column sits before its label.
	 *   <Core>_OnMarker()                  MarkCount += 1; MarkBtn.OnClicked calls it (row.lua post-hooks it)
	 * Design language story 41: a click anywhere on a side-panel list row selects it.
	 *   OnMouseButtonUp (override)         the left button: <Core>_OnRowClick(), then Unhandled (never handled); a press that
	 *                                       became a drag never reaches the release, a control captures its own press and release
	 *   <Core>_OnRowClick()                RowClickCount += 1; Lua's post-hook (focus.lua) selects the row
	 */
	FSlateBrush SolidBrush(const FLinearColor& C, FVector2D Size); // below, with the controls
	UK2Node_ComponentBoundEvent* BindEvent(UWidgetBlueprint* WBP, UEdGraph* EG, FGraph& G, FName Var, UClass* WidgetClass, FName DelegateName);
	UWidgetBlueprint* BuildRow(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sRow"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		const FString HoverFn = Core + TEXT("_OnHover");
		const FString DragStartFn = Core + TEXT("_OnDragStart"); // core story 38
		const FString DragCancelFn = Core + TEXT("_OnDragCancel");
		const FString MarkerFn = Core + TEXT("_OnMarker"); // core story 59
		const FString RowClickFn = Core + TEXT("_OnRowClick"); // design language story 41
		CheckNames({TEXT("SetBackground"), TEXT("SetBackgroundPadding"), TEXT("SetBackgroundMaterial"), TEXT("SetBackgroundSolid"), TEXT("SetBackgroundBox"), TEXT("SetTag"), *HoverFn,
			*DragStartFn, *DragCancelFn, *MarkerFn, *RowClickFn});

		UWidgetTree* T = WBP->WidgetTree;
		UBorder* Background = RootBackground(T);
		Background->SetVisibility(ESlateVisibility::Visible); // core story 36: the whole row is in the hit path
		T->RootWidget = Background;
		// Design language story 40: Stack (an Overlay) holds Outer and SelBar, so the bar, added last, paints over everything in
		// the row (a checkbox or a tile at the left edge covered it when it was Outer's first child).
		UOverlay* Stack = T->ConstructWidget<UOverlay>(UOverlay::StaticClass(), TEXT("Stack"));
		Stack->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		UBorderSlot* StackSlot = CastChecked<UBorderSlot>(Background->AddChild(Stack));
		StackSlot->SetPadding(FMargin(0.f));
		StackSlot->SetHorizontalAlignment(HAlign_Fill);
		StackSlot->SetVerticalAlignment(VAlign_Fill);
		// Core story 59: Outer holds the marker column and HBox.
		UHorizontalBox* Outer = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("Outer"));
		Outer->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Outer->bIsVariable = true;
		UOverlaySlot* OuterSlot = CastChecked<UOverlaySlot>(Stack->AddChild(Outer));
		OuterSlot->SetPadding(FMargin(0.f));
		OuterSlot->SetHorizontalAlignment(HAlign_Fill);
		OuterSlot->SetVerticalAlignment(VAlign_Fill);
		// Design language story 39 (C24): SelBar, a 2-unit Image at the row's left edge (white solid, hidden; Lua tints and shows it
		// on a selected flat row). An overlay layer above Outer: it takes no layout room and nothing in the row covers it.
		UImage* SelBar = T->ConstructWidget<UImage>(UImage::StaticClass(), TEXT("SelBar"));
		SelBar->SetBrush(SolidBrush(FLinearColor::White, FVector2D(2.f, 2.f)));
		SelBar->SetColorAndOpacity(FLinearColor::White);
		SelBar->SetVisibility(ESlateVisibility::Hidden);
		SelBar->bIsVariable = true;
		UOverlaySlot* SelBarSlot = CastChecked<UOverlaySlot>(Stack->AddChild(SelBar));
		SelBarSlot->SetPadding(FMargin(0.f));
		SelBarSlot->SetHorizontalAlignment(HAlign_Left);
		SelBarSlot->SetVerticalAlignment(VAlign_Fill);
		UButton* MarkBtn = T->ConstructWidget<UButton>(UButton::StaticClass(), TEXT("MarkBtn"));
		{
			FButtonStyle St;
			const FLinearColor None(1.f, 1.f, 1.f, 0.f);
			St.SetNormal(SolidBrush(None, FVector2D::ZeroVector));
			St.SetHovered(SolidBrush(None, FVector2D::ZeroVector));
			St.SetPressed(SolidBrush(None, FVector2D::ZeroVector));
			St.SetDisabled(SolidBrush(None, FVector2D::ZeroVector));
			St.SetNormalPadding(FMargin(0.f));
			St.SetPressedPadding(FMargin(0.f));
			MarkBtn->SetStyle(St);
		}
		PRAGMA_DISABLE_DEPRECATION_WARNINGS
		MarkBtn->IsFocusable = false; // never a focus stop (read when its SButton is built)
		PRAGMA_ENABLE_DEPRECATION_WARNINGS
		MarkBtn->SetVisibility(ESlateVisibility::Collapsed);
		MarkBtn->bIsVariable = true;
		UHorizontalBoxSlot* MarkSlot = CastChecked<UHorizontalBoxSlot>(Outer->AddChild(MarkBtn));
		MarkSlot->SetPadding(FMargin(0.f));
		MarkSlot->SetHorizontalAlignment(HAlign_Left);
		MarkSlot->SetVerticalAlignment(VAlign_Fill);
		USizeBox* MarkBox = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("MarkBox"));
		MarkBox->SetWidthOverride(16.f); // theme.marker.column
		MarkBox->SetVisibility(ESlateVisibility::HitTestInvisible);
		MarkBox->bIsVariable = true;
		UButtonSlot* MarkBoxSlot = CastChecked<UButtonSlot>(MarkBtn->AddChild(MarkBox));
		MarkBoxSlot->SetPadding(FMargin(0.f));
		MarkBoxSlot->SetHorizontalAlignment(HAlign_Fill);
		MarkBoxSlot->SetVerticalAlignment(VAlign_Fill);
		UImage* Dot = T->ConstructWidget<UImage>(UImage::StaticClass(), TEXT("Dot"));
		{
			UTexture2D* DotTex = LoadObject<UTexture2D>(nullptr, *(Dir / TEXT("Icons/T_Dot.T_Dot")));
			if (!DotTex) { UE_LOG(LogCoreGen, Error, TEXT("ROW: %s/Icons/T_Dot is not there (BuildIcons runs first)"), *Dir); return nullptr; }
			FSlateBrush DotBrush;
			DotBrush.SetResourceObject(DotTex);
			DotBrush.ImageSize = FVector2D(8.f, 8.f); // theme.marker.dot
			Dot->SetBrush(DotBrush);
		}
		Dot->SetColorAndOpacity(FLinearColor::White);
		Dot->SetVisibility(ESlateVisibility::Hidden);
		Dot->bIsVariable = true;
		USizeBoxSlot* DotSlot = CastChecked<USizeBoxSlot>(MarkBox->AddChild(Dot));
		DotSlot->SetHorizontalAlignment(HAlign_Center);
		DotSlot->SetVerticalAlignment(VAlign_Center);
		UHorizontalBox* HBox = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("HBox"));
		HBox->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		HBox->bIsVariable = true;
		UHorizontalBoxSlot* BoxSlot = CastChecked<UHorizontalBoxSlot>(Outer->AddChild(HBox));
		BoxSlot->SetPadding(FMargin(0.f));
		BoxSlot->SetSize(FSlateChildSize(ESlateSizeRule::Fill));
		BoxSlot->SetHorizontalAlignment(HAlign_Fill);
		BoxSlot->SetVerticalAlignment(VAlign_Fill);
		for (const TCHAR* W : {TEXT("Background"), TEXT("Stack"), TEXT("Outer"), TEXT("SelBar"), TEXT("MarkBtn"), TEXT("MarkBox"), TEXT("Dot"), TEXT("HBox")}) WBP->OnVariableAdded(W);

		FFunc SetBg = AddSetBackground(WBP);
		FFunc SetPad = AddFunction(WBP, TEXT("SetBackgroundPadding"), {{TEXT("Padding"), RealT()}}, {});
		FFunc SetTag = AddTag(WBP);
		FMaterialFns Mat = AddBackgroundMaterial(WBP);
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("HoverCount"), IntT(), TEXT("0"));
		FFunc OnHover = AddFunction(WBP, FName(HoverFn), {}, {});
		// Core story 38: drag to reorder.
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("Draggable"), BoolT(), TEXT("false"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("DragOp"), ObjT(UDragDropOperation::StaticClass()), TEXT(""));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("DragOk"), BoolT(), TEXT("false"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("DragCount"), IntT(), TEXT("0"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("DragCancelCount"), IntT(), TEXT("0"));
		FFunc OnDragStart = AddFunction(WBP, FName(DragStartFn), {}, {});
		FFunc OnDragCancel = AddFunction(WBP, FName(DragCancelFn), {}, {});
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("MarkCount"), IntT(), TEXT("0")); // core story 59
		FFunc OnMarker = AddFunction(WBP, FName(MarkerFn), {}, {});
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("RowClickCount"), IntT(), TEXT("0")); // design language story 41
		FFunc OnRowClick = AddFunction(WBP, FName(RowClickFn), {}, {});
		if (!Compile(WBP)) return nullptr;
		FillBackground(WBP, SetBg, SetPad);
		FillTag(WBP, SetTag);
		FillBackgroundMaterial(WBP, Mat);
		FillCounter(WBP, OnHover, TEXT("HoverCount"));
		FillCounter(WBP, OnDragStart, TEXT("DragCount"));
		FillCounter(WBP, OnDragCancel, TEXT("DragCancelCount"));
		FillCounter(WBP, OnMarker, TEXT("MarkCount"));
		FillCounter(WBP, OnRowClick, TEXT("RowClickCount"));
		{
			// Design language story 41: OnMouseButtonUp -> the left button ? (<Core>_OnRowClick(), Unhandled) : Unhandled.
			UEdGraph* Gr = nullptr;
			UK2Node_FunctionEntry* Entry = nullptr;
			UK2Node_FunctionResult* Yes = nullptr;
			if (!OverrideGraph(WBP, TEXT("OnMouseButtonUp"), Gr, Entry, Yes)) return nullptr;
			FGraph G(WBP, Gr);
			G.X = 400;
			UEdGraphPin* Ev = G.Pin(Entry, TEXT("MouseEvent"));
			UK2Node_CallFunction* Btn = G.Call(UKismetInputLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetInputLibrary, PointerEvent_GetEffectingButton));
			G.Link(Ev, G.Pin(Btn, TEXT("Input")));
			UK2Node_CallFunction* Left = KeyIs(G, G.Pin(Btn, PN_Ret), EKeys::LeftMouseButton);
			UK2Node_IfThenElse* Br = G.Branch();
			G.Link(Left, PN_Ret, Br, UEdGraphSchema_K2::PN_Condition);
			UK2Node_CallFunction* Call = G.CallSelf(FName(RowClickFn));
			G.Chain({Entry, Br});
			G.Link(Br, UEdGraphSchema_K2::PN_Then, Call, PN_Exec);
			UK2Node_CallFunction* U = G.Call(UWidgetBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidgetBlueprintLibrary, Unhandled));
			G.Place(Yes);
			G.Link(Call, PN_Then, Yes, PN_Exec);
			G.Link(U, PN_Ret, Yes, PN_Ret);
			UK2Node_FunctionResult* No = ExtraResult(G, Yes);
			UK2Node_CallFunction* U2 = G.Call(UWidgetBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidgetBlueprintLibrary, Unhandled));
			G.Link(Br, UEdGraphSchema_K2::PN_Else, No, PN_Exec);
			G.Link(U2, PN_Ret, No, PN_Ret);
		}
		{
			// Core story 38: OnMouseButtonDown -> Draggable and the left button ? DetectDragIfPressed : Unhandled.
			UEdGraph* Gr = nullptr;
			UK2Node_FunctionEntry* Entry = nullptr;
			UK2Node_FunctionResult* Yes = nullptr;
			if (!OverrideGraph(WBP, TEXT("OnMouseButtonDown"), Gr, Entry, Yes)) return nullptr;
			FGraph G(WBP, Gr);
			G.X = 400;
			UEdGraphPin* Ev = G.Pin(Entry, TEXT("MouseEvent"));
			UK2Node_VariableGet* GetDraggable = G.Get(TEXT("Draggable"));
			UK2Node_CallFunction* Btn = G.Call(UKismetInputLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetInputLibrary, PointerEvent_GetEffectingButton));
			G.Link(Ev, G.Pin(Btn, TEXT("Input")));
			UK2Node_CallFunction* Left = KeyIs(G, G.Pin(Btn, PN_Ret), EKeys::LeftMouseButton);
			UK2Node_CallFunction* And = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, BooleanAND));
			G.Link(GetDraggable, TEXT("Draggable"), And, TEXT("A"));
			G.Link(Left, PN_Ret, And, TEXT("B"));
			UK2Node_IfThenElse* Br = G.Branch();
			G.Link(And, PN_Ret, Br, UEdGraphSchema_K2::PN_Condition);
			G.Chain({Entry, Br});
			UK2Node_CallFunction* Detect = G.Call(UWidgetBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidgetBlueprintLibrary, DetectDragIfPressed));
			G.Link(Ev, G.Pin(Detect, TEXT("PointerEvent")));
			G.Default(Detect, TEXT("DragKey"), EKeys::LeftMouseButton.GetFName().ToString());
			G.Link(Br, UEdGraphSchema_K2::PN_Then, Detect, PN_Exec);
			G.Place(Yes);
			G.Link(Detect, PN_Then, Yes, PN_Exec);
			G.Link(Detect, PN_Ret, Yes, PN_Ret);
			UK2Node_FunctionResult* No = ExtraResult(G, Yes);
			UK2Node_CallFunction* U = G.Call(UWidgetBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidgetBlueprintLibrary, Unhandled));
			G.Link(Br, UEdGraphSchema_K2::PN_Else, No, PN_Exec);
			G.Link(U, PN_Ret, No, PN_Ret);
		}
		{
			// Core story 38: OnDragDetected -> DragOp = new operation, DragOk = false, <Core>_OnDragStart(),
			// Operation = DragOk ? DragOp : None.
			UEdGraph* Gr = nullptr;
			UK2Node_FunctionEntry* Entry = nullptr;
			UK2Node_FunctionResult* Yes = nullptr;
			if (!OverrideGraph(WBP, TEXT("OnDragDetected"), Gr, Entry, Yes)) return nullptr;
			FGraph G(WBP, Gr);
			G.X = 400;
			UK2Node_CallFunction* Make = G.Call(UWidgetBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidgetBlueprintLibrary, CreateDragDropOperation));
			G.K2->TrySetDefaultObject(*G.Pin(Make, TEXT("OperationClass")), UDragDropOperation::StaticClass());
			UK2Node_VariableSet* SetOp = G.Set(TEXT("DragOp"));
			G.Link(Make, PN_Ret, SetOp, TEXT("DragOp"));
			UK2Node_VariableSet* SetOk = G.Set(TEXT("DragOk"));
			G.Default(SetOk, TEXT("DragOk"), TEXT("false"));
			UK2Node_CallFunction* Call = G.CallSelf(FName(DragStartFn));
			UK2Node_VariableGet* GetOk = G.Get(TEXT("DragOk"));
			UK2Node_IfThenElse* Br = G.Branch();
			G.Link(GetOk, TEXT("DragOk"), Br, UEdGraphSchema_K2::PN_Condition);
			G.Chain({Entry, Make, SetOp, SetOk, Call, Br});
			UK2Node_VariableGet* GetOp = G.Get(TEXT("DragOp"));
			G.Place(Yes);
			G.Link(Br, UEdGraphSchema_K2::PN_Then, Yes, PN_Exec);
			G.Link(GetOp, TEXT("DragOp"), Yes, TEXT("Operation"));
			UK2Node_FunctionResult* No = ExtraResult(G, Yes);
			G.Link(Br, UEdGraphSchema_K2::PN_Else, No, PN_Exec);
		}
		{
			// Event graph: OnMouseEnter -> <Core>_OnHover(), nothing else (core story 36).
			UEdGraph* EG = FBlueprintEditorUtils::FindEventGraph(WBP);
			ClearGraph(WBP, EG);
			FGraph G(WBP, EG);
			int32 Y = 0;
			UK2Node_Event* Enter = FKismetEditorUtilities::AddDefaultEventNode(WBP, EG, TEXT("OnMouseEnter"), UUserWidget::StaticClass(), Y);
			if (!Enter) { UE_LOG(LogCoreGen, Error, TEXT("ROW: no OnMouseEnter event node")); return nullptr; }
			Enter->SetEnabledState(ENodeEnabledState::Enabled, false);
			G.X = 400;
			G.Chain({Enter, G.CallSelf(FName(HoverFn))});
			// Core story 38: OnDragCancelled -> <Core>_OnDragCancel().
			Y += 300;
			UK2Node_Event* Cancelled = FKismetEditorUtilities::AddDefaultEventNode(WBP, EG, TEXT("OnDragCancelled"), UUserWidget::StaticClass(), Y);
			if (!Cancelled) { UE_LOG(LogCoreGen, Error, TEXT("ROW: no OnDragCancelled event node")); return nullptr; }
			Cancelled->SetEnabledState(ENodeEnabledState::Enabled, false);
			G.Chain({Cancelled, G.CallSelf(FName(DragCancelFn))});
			// Core story 59: MarkBtn.OnClicked -> <Core>_OnMarker().
			UK2Node_ComponentBoundEvent* Marked = BindEvent(WBP, EG, G, TEXT("MarkBtn"), UButton::StaticClass(), TEXT("OnClicked"));
			G.Chain({Marked, G.CallSelf(FName(MarkerFn))});
		}
		if (!Compile(WBP)) return nullptr;
		const bool bOwnEnter = WBP->GeneratedClass->FindFunctionByName(TEXT("OnMouseEnter"), EIncludeSuperFlag::ExcludeSuper) != nullptr;
		const bool bOwnHover = WBP->GeneratedClass->FindFunctionByName(FName(HoverFn), EIncludeSuperFlag::ExcludeSuper) != nullptr;
		UE_LOG(LogCoreGen, Display, TEXT("ROW %s OnMouseEnter override=%s %s=%s"), *WBP->GetPathName(),
			bOwnEnter ? TEXT("true") : TEXT("false"), *HoverFn, bOwnHover ? TEXT("true") : TEXT("false"));
		if (!bOwnEnter || !bOwnHover) { UE_LOG(LogCoreGen, Error, TEXT("ROW: the OnMouseEnter override or %s did not compile into the class"), *HoverFn); return nullptr; }
		// Core story 38: the drag overrides and counters.
		bool bDragAll = true;
		for (const FString& Fn : {FString(TEXT("OnMouseButtonDown")), FString(TEXT("OnDragDetected")), FString(TEXT("OnDragCancelled")), FString(TEXT("OnMouseButtonUp")), DragStartFn, DragCancelFn, MarkerFn, RowClickFn})
		{
			const bool bOwn = WBP->GeneratedClass->FindFunctionByName(FName(Fn), EIncludeSuperFlag::ExcludeSuper) != nullptr;
			UE_LOG(LogCoreGen, Display, TEXT("ROW %s %s=%s"), *WBP->GetPathName(), *Fn, bOwn ? TEXT("true") : TEXT("false"));
			bDragAll &= bOwn;
		}
		if (!bDragAll) { UE_LOG(LogCoreGen, Error, TEXT("ROW: a drag override or counter did not compile into the class")); return nullptr; }
		if (!Save(WBP)) return nullptr;
		return WBP;
	}

	/**
	 * Core story 38: WBP_<Core>Lift, the lifted copy of a dragged row (the drag visual Slate draws at the pointer):
	 * SizeBox "Box" -> Border "Background" -> HorizontalBox "HBox", all hit-test invisible. Lua sizes it like the row,
	 * gives it the band's look and puts copies of the row's texts into HBox (images and controls are not copied).
	 * Functions:
	 *   SetLiftSize(W, H: Float)                                                Box width and height overrides
	 *   SetBackground(R, G, B, A), SetBackgroundPadding(Padding)                as on the text widget
	 *   SetBackgroundMaterial(Material, R, G, B, A, Padding), SetBackgroundSolid() as on the text widget
	 */
	UWidgetBlueprint* BuildLift(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sLift"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		CheckNames({TEXT("SetLiftSize"), TEXT("SetBackground"), TEXT("SetBackgroundPadding"), TEXT("SetBackgroundMaterial"), TEXT("SetBackgroundSolid"), TEXT("SetBackgroundBox")});
		UWidgetTree* T = WBP->WidgetTree;
		USizeBox* Box = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("Box"));
		Box->SetVisibility(ESlateVisibility::HitTestInvisible);
		Box->bIsVariable = true;
		T->RootWidget = Box;
		UBorder* Background = RootBackground(T);
		Background->SetVisibility(ESlateVisibility::HitTestInvisible);
		USizeBoxSlot* BgSlot = CastChecked<USizeBoxSlot>(Box->AddChild(Background));
		BgSlot->SetHorizontalAlignment(HAlign_Fill);
		BgSlot->SetVerticalAlignment(VAlign_Fill);
		UHorizontalBox* HBox = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("HBox"));
		HBox->SetVisibility(ESlateVisibility::HitTestInvisible);
		HBox->bIsVariable = true;
		UBorderSlot* BoxSlot = CastChecked<UBorderSlot>(Background->AddChild(HBox));
		BoxSlot->SetPadding(FMargin(0.f));
		BoxSlot->SetHorizontalAlignment(HAlign_Fill);
		BoxSlot->SetVerticalAlignment(VAlign_Fill);
		for (const TCHAR* W : {TEXT("Box"), TEXT("Background"), TEXT("HBox")}) WBP->OnVariableAdded(W);

		FFunc SetSize = AddFunction(WBP, TEXT("SetLiftSize"), {{TEXT("W"), RealT()}, {TEXT("H"), RealT()}}, {});
		FFunc SetBg = AddSetBackground(WBP);
		FFunc SetPad = AddFunction(WBP, TEXT("SetBackgroundPadding"), {{TEXT("Padding"), RealT()}}, {});
		FMaterialFns Mat = AddBackgroundMaterial(WBP);
		if (!Compile(WBP)) return nullptr;
		FillBackground(WBP, SetBg, SetPad);
		FillBackgroundMaterial(WBP, Mat);
		{
			FGraph G(WBP, SetSize.G);
			UK2Node_VariableGet* GetBox = G.Get(TEXT("Box"));
			UK2Node_CallFunction* SetW = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, SetWidthOverride));
			G.Link(GetBox, TEXT("Box"), SetW, PN_Self);
			G.Link(SetSize.Entry, TEXT("W"), SetW, TEXT("InWidthOverride"));
			UK2Node_CallFunction* SetH = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, SetHeightOverride));
			G.Link(GetBox, TEXT("Box"), SetH, PN_Self);
			G.Link(SetSize.Entry, TEXT("H"), SetH, TEXT("InHeightOverride"));
			G.Chain({SetSize.Entry, SetW, SetH});
		}
		if (!Compile(WBP) || !Save(WBP)) return nullptr;
		UE_LOG(LogCoreGen, Display, TEXT("LIFT %s generated"), *WBP->GetPathName());
		return WBP;
	}

	/**
	 * Core story 55: one 128x128 PNG imported as a UI texture (as an icon). Returns false (logged) on any failure.
	 */
	bool ImportPng(const FString& File, const FString& LongName, const TCHAR* What)
	{
		if (!FPaths::FileExists(File))
		{
			UE_LOG(LogCoreGen, Error, TEXT("%s: %s is missing"), What, *File);
			return false;
		}
		FImage Image;
		if (!FImageUtils::LoadImage(*File, Image))
		{
			UE_LOG(LogCoreGen, Error, TEXT("%s: %s could not be read as an image"), What, *File);
			return false;
		}
		if (Image.SizeX != 128 || Image.SizeY != 128)
		{
			UE_LOG(LogCoreGen, Error, TEXT("%s: %s is %dx%d; they must be 128x128"), What, *File, Image.SizeX, Image.SizeY);
			return false;
		}
		Image.ChangeFormat(ERawImageFormat::BGRA8, EGammaSpace::sRGB);
		const FString Asset = FPackageName::GetShortName(LongName);
		UPackage* Pkg = CreatePackage(*LongName);
		Pkg->FullyLoad();
		UTexture2D* Tex = NewObject<UTexture2D>(Pkg, FName(*Asset), RF_Public | RF_Standalone);
		Tex->PreEditChange(nullptr);
		Tex->Source.Init(Image);
		Tex->SRGB = true;
		Tex->MipGenSettings = TMGS_NoMipmaps;
		Tex->CompressionSettings = TC_EditorIcon; // UserInterface2D (RGBA), uncompressed
		Tex->LODGroup = TEXTUREGROUP_UI;
		Tex->NeverStream = true;
		Tex->PostEditChange();
		if (!Save(Tex)) return false;
		UE_LOG(LogCoreGen, Display, TEXT("%s %s <- %s (%dx%d)"), What, *LongName, *File, Image.SizeX, Image.SizeY);
		return true;
	}

	/**
	 * Core story 55: the key-hint glyphs, a subset of Kenney's Input Prompts 1.5A (CC0; art/glyphs/README.md). Each
	 * <file>.png in -GlyphDir (build.ps1 passes art/glyphs) becomes /Game/Mods/<Core>/Glyphs/T_<file>, imported as an
	 * icon is (128x128). Lua draws them untinted. An unreadable PNG fails the build.
	 */
	bool BuildGlyphs(const FString& Dir, const FString& GlyphDir)
	{
		if (GlyphDir.IsEmpty())
		{
			UE_LOG(LogCoreGen, Error, TEXT("GLYPHS: pass -GlyphDir=<the art/glyphs folder> (build.ps1 does)"));
			return false;
		}
		// UI design system story 49: every *.png in the folder (the pad glyphs and the whole keyboard set); build.ps1
		// checks the pak against the names theme.lua draws.
		TArray<FString> Found;
		IFileManager::Get().FindFiles(Found, *FPaths::Combine(GlyphDir, TEXT("*.png")), true, false);
		Found.Sort();
		if (Found.Num() == 0)
		{
			UE_LOG(LogCoreGen, Error, TEXT("GLYPHS: no .png files in %s"), *GlyphDir);
			return false;
		}
		for (const FString& File : Found)
		{
			const FString G = FPaths::GetBaseFilename(File);
			if (!ImportPng(FPaths::Combine(GlyphDir, File), Dir / TEXT("Glyphs") / (FString(TEXT("T_")) + G), TEXT("GLYPH"))) return false;
		}
		return true;
	}

	/**
	 * Core story 24: core's icons. Each <file>.png in -IconDir (build.ps1 passes art/icons) becomes the texture
	 * /Game/Mods/<Core>/Icons/T_<Key in CamelCase>: UserInterface2D (TC_EditorIcon, uncompressed RGBA), no mips, the UI
	 * texture group, never streamed, sRGB. The PNGs must be 128x128 (white on transparent; Lua tints them). A missing or
	 * unreadable PNG fails the build: the pak would otherwise ship without an icon the Lua names.
	 */
	bool BuildIcons(const FString& Dir, const FString& IconDir)
	{
		struct FIcon { const TCHAR* File; const TCHAR* Asset; };
		const FIcon Icons[] = {
			{TEXT("gear"), TEXT("T_Gear")}, {TEXT("checkbox-on"), TEXT("T_CheckboxOn")}, {TEXT("checkbox-off"), TEXT("T_CheckboxOff")},
			{TEXT("lock"), TEXT("T_Lock")}, {TEXT("warning"), TEXT("T_Warning")}, {TEXT("restart"), TEXT("T_Restart")},
			// Mod Manager story 12 (core 0.21.0): the scope icons.
			{TEXT("scope-host"), TEXT("T_ScopeHost")}, {TEXT("scope-client"), TEXT("T_ScopeClient")},
			{TEXT("scope-host-plus"), TEXT("T_ScopeHostPlus")}, {TEXT("scope-both"), TEXT("T_ScopeBoth")},
			{TEXT("scope-unknown"), TEXT("T_ScopeUnknown")},
			// Core story 59 (core 0.37.0): the notice bar's info and error icons and the row marker's dot (WBP_<Core>Row
			// references T_Dot itself).
			{TEXT("info"), TEXT("T_Info")}, {TEXT("error"), TEXT("T_Error")}, {TEXT("dot"), TEXT("T_Dot")},
			// UI design system story 9: the drop-down's chevron and tick, the filter line's CLEAR glyphs (core's art,
			// theme.coreArt).
			{TEXT("chevron"), TEXT("T_Chevron")}, {TEXT("tick"), TEXT("T_Tick")}, {TEXT("glyph-r"), TEXT("T_GlyphR")},
			{TEXT("glyph-rs"), TEXT("T_GlyphRs")},
		};
		if (IconDir.IsEmpty())
		{
			UE_LOG(LogCoreGen, Error, TEXT("ICONS: pass -IconDir=<the art/icons folder> (build.ps1 does)"));
			return false;
		}
		for (const FIcon& I : Icons)
		{
			const FString File = FPaths::Combine(IconDir, FString(I.File) + TEXT(".png"));
			if (!FPaths::FileExists(File))
			{
				UE_LOG(LogCoreGen, Error, TEXT("ICONS: %s is missing"), *File);
				return false;
			}
			FImage Image;
			if (!FImageUtils::LoadImage(*File, Image))
			{
				UE_LOG(LogCoreGen, Error, TEXT("ICONS: %s could not be read as an image"), *File);
				return false;
			}
			if (Image.SizeX != 128 || Image.SizeY != 128)
			{
				UE_LOG(LogCoreGen, Error, TEXT("ICONS: %s is %dx%d; core's icons are 128x128"), *File, Image.SizeX, Image.SizeY);
				return false;
			}
			Image.ChangeFormat(ERawImageFormat::BGRA8, EGammaSpace::sRGB);
			const FString LongName = Dir / TEXT("Icons") / I.Asset;
			UPackage* Pkg = CreatePackage(*LongName);
			Pkg->FullyLoad();
			UTexture2D* Tex = NewObject<UTexture2D>(Pkg, FName(I.Asset), RF_Public | RF_Standalone);
			Tex->PreEditChange(nullptr);
			Tex->Source.Init(Image);
			Tex->SRGB = true;
			Tex->MipGenSettings = TMGS_NoMipmaps;
			Tex->CompressionSettings = TC_EditorIcon; // UserInterface2D (RGBA), uncompressed
			Tex->LODGroup = TEXTUREGROUP_UI;
			Tex->NeverStream = true;
			Tex->PostEditChange();
			if (!Save(Tex)) return false;
			UE_LOG(LogCoreGen, Display, TEXT("ICON %s <- %s (%dx%d)"), *LongName, *File, Image.SizeX, Image.SizeY);
		}
		return true;
	}

	/**
	 * WBP_<Core>Image (core story 24): SizeBox "Box" (32 x 32, self-hit-test-invisible) -> Overlay "Layers"
	 * (self-hit-test-invisible) -> [Image "Shadow" (design language ticket 54: fills, hit-test invisible, tint alpha 0,
	 * drawn 1 unit right and down), Image "Img" (fills the box, hit-test invisible, tint alpha 0: nothing drawn until Lua
	 * sets a texture and a tint)]. Lua sets Img visible only while the image has a tooltip. Functions:
	 *   SetImageTexture(Texture: Object)   Img's and Shadow's brush resource = Texture (one of core's icons, or an
	 *                                      allow-listed game texture loaded by path at runtime; nothing of the game's is
	 *                                      cooked in)
	 *   ClearImageTexture()                both brush resources cleared
	 *   SetImageShadow(A: Float)           Shadow.SetColorAndOpacity((0, 0, 0, A))
	 *   SetImageSize(W, H: Float)          Box width and height overrides
	 *   SetImageTint(R, G, B, A: Float)    Img.SetColorAndOpacity((R, G, B, A))
	 *   SetTag(NewTag: String)             CoreTag = NewTag
	 */
	UWidgetBlueprint* BuildImage(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sImage"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		CheckNames({TEXT("SetImageTexture"), TEXT("ClearImageTexture"), TEXT("SetImageSize"), TEXT("SetImageTint"), TEXT("SetImageShadow"), TEXT("SetTag")});

		UWidgetTree* T = WBP->WidgetTree;
		USizeBox* Box = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("Box"));
		Box->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Box->SetWidthOverride(32.f);
		Box->SetHeightOverride(32.f);
		Box->bIsVariable = true;
		T->RootWidget = Box;
		UOverlay* Layers = T->ConstructWidget<UOverlay>(UOverlay::StaticClass(), TEXT("Layers"));
		Layers->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		USizeBoxSlot* LayersSlot = CastChecked<USizeBoxSlot>(Box->AddChild(Layers));
		LayersSlot->SetHorizontalAlignment(HAlign_Fill);
		LayersSlot->SetVerticalAlignment(VAlign_Fill);
		UImage* Shadow = T->ConstructWidget<UImage>(UImage::StaticClass(), TEXT("Shadow"));
		Shadow->SetVisibility(ESlateVisibility::HitTestInvisible);
		Shadow->SetColorAndOpacity(FLinearColor(0.f, 0.f, 0.f, 0.f));
		Shadow->SetRenderTranslation(FVector2D(1.f, 1.f));
		Shadow->bIsVariable = true;
		UImage* Img = T->ConstructWidget<UImage>(UImage::StaticClass(), TEXT("Img"));
		Img->SetVisibility(ESlateVisibility::HitTestInvisible);
		Img->SetColorAndOpacity(FLinearColor(1.f, 1.f, 1.f, 0.f));
		Img->bIsVariable = true;
		for (UImage* Layer : {Shadow, Img})
		{
			UOverlaySlot* LayerSlot = CastChecked<UOverlaySlot>(Layers->AddChild(Layer));
			LayerSlot->SetHorizontalAlignment(HAlign_Fill);
			LayerSlot->SetVerticalAlignment(VAlign_Fill);
		}
		WBP->OnVariableAdded(TEXT("Box"));
		WBP->OnVariableAdded(TEXT("Layers")); // every widget in the tree needs its GUID, variable or not
		WBP->OnVariableAdded(TEXT("Shadow"));
		WBP->OnVariableAdded(TEXT("Img"));

		FFunc SetTex = AddFunction(WBP, TEXT("SetImageTexture"), {{TEXT("Texture"), ObjT(UObject::StaticClass())}}, {});
		FFunc ClearTex = AddFunction(WBP, TEXT("ClearImageTexture"), {}, {});
		FFunc SetSize = AddFunction(WBP, TEXT("SetImageSize"), {{TEXT("W"), RealT()}, {TEXT("H"), RealT()}}, {});
		FFunc SetTint = AddFunction(WBP, TEXT("SetImageTint"), {{TEXT("R"), RealT()}, {TEXT("G"), RealT()}, {TEXT("B"), RealT()}, {TEXT("A"), RealT()}}, {});
		FFunc SetShadow = AddFunction(WBP, TEXT("SetImageShadow"), {{TEXT("A"), RealT()}}, {});
		FFunc SetTag = AddTag(WBP);
		if (!Compile(WBP)) return nullptr;
		FillTag(WBP, SetTag);
		{
			FGraph G(WBP, SetTex.G);
			UK2Node_VariableGet* GetImg = G.Get(TEXT("Img"));
			UK2Node_CallFunction* Set = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetBrushResourceObject));
			G.Link(GetImg, TEXT("Img"), Set, PN_Self);
			G.Link(SetTex.Entry, TEXT("Texture"), Set, TEXT("ResourceObject"));
			UK2Node_VariableGet* GetShadow = G.Get(TEXT("Shadow"));
			UK2Node_CallFunction* SetS = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetBrushResourceObject));
			G.Link(GetShadow, TEXT("Shadow"), SetS, PN_Self);
			G.Link(SetTex.Entry, TEXT("Texture"), SetS, TEXT("ResourceObject"));
			G.Chain({SetTex.Entry, Set, SetS});
		}
		{
			FGraph G(WBP, ClearTex.G);
			UK2Node_VariableGet* GetImg = G.Get(TEXT("Img"));
			UK2Node_CallFunction* Set = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetBrushResourceObject));
			G.Link(GetImg, TEXT("Img"), Set, PN_Self);
			UK2Node_VariableGet* GetShadow = G.Get(TEXT("Shadow"));
			UK2Node_CallFunction* SetS = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetBrushResourceObject));
			G.Link(GetShadow, TEXT("Shadow"), SetS, PN_Self);
			G.Chain({ClearTex.Entry, Set, SetS});
		}
		{
			FGraph G(WBP, SetShadow.G);
			UK2Node_VariableGet* GetShadow = G.Get(TEXT("Shadow"));
			UK2Node_CallFunction* Make = ColorAlphaFrom(G, SetShadow.Entry, TEXT("A"), TEXT("0.0"), TEXT("0.0"), TEXT("0.0"));
			UK2Node_CallFunction* Set = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetColorAndOpacity));
			G.Link(GetShadow, TEXT("Shadow"), Set, PN_Self);
			G.Link(Make, PN_Ret, Set, TEXT("InColorAndOpacity"));
			G.Chain({SetShadow.Entry, Set});
		}
		{
			FGraph G(WBP, SetSize.G);
			UK2Node_VariableGet* GetBox = G.Get(TEXT("Box"));
			UK2Node_CallFunction* SetW = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, SetWidthOverride));
			G.Link(GetBox, TEXT("Box"), SetW, PN_Self);
			G.Link(SetSize.Entry, TEXT("W"), SetW, TEXT("InWidthOverride"));
			UK2Node_CallFunction* SetH = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, SetHeightOverride));
			G.Link(GetBox, TEXT("Box"), SetH, PN_Self);
			G.Link(SetSize.Entry, TEXT("H"), SetH, TEXT("InHeightOverride"));
			G.Chain({SetSize.Entry, SetW, SetH});
		}
		{
			FGraph G(WBP, SetTint.G);
			UK2Node_VariableGet* GetImg = G.Get(TEXT("Img"));
			UK2Node_CallFunction* Make = ColorFrom(G, SetTint.Entry, TEXT(""));
			UK2Node_CallFunction* Set = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetColorAndOpacity));
			G.Link(GetImg, TEXT("Img"), Set, PN_Self);
			G.Link(Make, PN_Ret, Set, TEXT("InColorAndOpacity"));
			G.Chain({SetTint.Entry, Set});
		}
		if (!Compile(WBP) || !Save(WBP)) return nullptr;
		return WBP;
	}

	/**
	 * WBP_<Core>Screen (story 2, the window stack; core story 27, the card and the keys): Overlay "Root" ->
	 * [Border "Backdrop" (Visible: hit-testable, so it blocks everything below; solid, colour (0, 0, 0, 0.85)),
	 * Border "Card" (centred both ways, self-hit-test-invisible, solid; Lua sets its colour and padding from
	 * theme.window) -> SizeBox "Inner" (Lua sets its width and height to the content's hug size) -> CanvasPanel "Canvas"
	 * (self-hit-test-invisible; the window's elements go here, so their corners are the card's inner area)]. Lua adds it
	 * to the viewport above the menu. The class default is focusable, so the top window can hold keyboard focus. Root's
	 * navigation rules are Stop in every direction: Slate's own (analog stick) navigation never leaves the window.
	 * Functions:
	 *   SetBackdrop(R, G, B, A: Float)      Backdrop.SetBrushColor((R, G, B, A))
	 *   SetTag(NewTag: String)              CoreTag = NewTag
	 *   <Core>_OnNav()                      NavCount += 1; the OnPreviewKeyDown override calls it and nothing else; each
	 *                                       dependent's Lua post-hooks it by full path and sets NavHandled
	 *   OnPreviewKeyDown (override)         NavDir = Key_GetNavigationDirectionFromKey (EUINavigation as an int: Left 0,
	 *                                       Right 1, Up 2, Down 3, Next 4, Previous 5, Invalid 7), NavAction =
	 *                                       Key_GetNavigationActionFromKey (Accept 0, Back 1, Invalid 3), Escape and
	 *                                       Gamepad_FaceButton_Right always Back; NavKey (UI-18: 1 FaceButton_Left,
	 *                                       2 FaceButton_Top, 3 LeftShoulder or Q, 4 RightShoulder or E, 5 right thumb;
	 *                                       story 38: 6 Delete, 7 Shift+Delete, 8 Ctrl+F, 9 F2, 10 F1; else 0); NavHandled = false; <Core>_OnNav();
	 *                                       Handled when NavHandled, else Unhandled
	 *   <Core>_OnNavUp()                    NavUpCount += 1 (core story 38)
	 *   OnKeyUp (override)                  the same as OnPreviewKeyDown, calling <Core>_OnNavUp: a key's release that
	 *                                       bubbled to the window (core story 38: releasing A / Enter drops a held row)
	 * Core story 55 (fixed windows, key hints, popups): Card clips to its bounds and holds VerticalBox "CardBox" ->
	 * [Inner, SizeBox "HintBox" (the key-hint bar, Collapsed until Lua shows it: HintRule, HintLeft, HintRight)].
	 *   <Core>_OnBackdrop()                 BackdropCount += 1; each dependent's Lua post-hooks it and sets
	 *                                       BackdropHandled when it closed the window (dismiss = "outside")
	 *   OnMouseButtonDown (override)        the left button outside Card's geometry (IsUnderLocation of the pointer's
	 *                                       screen position): BackdropHandled = false, <Core>_OnBackdrop(), then Handled
	 *                                       when BackdropHandled; any other press (on the card, another button)
	 *                                       Unhandled, as before (the backdrop still blocks what lies below)
	 * UI design system story 2 (G2; the solid card stays the default):
	 *   SetCardBox(Material, R, G, B, A, SizeX, SizeY, Margin: Float)   Card's brush the material as a 9-slice Box, its
	 *                                       brush colour (R, G, B, A)
	 *   SetCardSolid(R, G, B, A: Float)     Card's solid brush back, in (R, G, B, A)
	 * UI design system story 3 (the standard panel; every widget below is Collapsed by default, so a window that never
	 * calls these setters looks and lays out as before): CardBox is [SizeBox "TabArea" -> HorizontalBox "TabRow" (the
	 * tab bar's place, centred), Image "TabRule" (the divider under it), VerticalBox "BannerArea" (a notice or a row at
	 * the card's inner width), SizeBox "BodyBox" -> ScrollBox "Body" (the scrolling body, empty until panel mode), Inner,
	 * HintBox]; Root also holds VerticalBox "TitleBlock" (top left, outside the card) -> [TextBlock "Eyebrow", TextBlock
	 * "Title"].
	 *   SetPanelMode(On: Bool)              On: Inner moves into Body and BodyBox shows. Off: BodyBox, TitleBlock, TabArea,
	 *                                       TabRule and BannerArea Collapsed, Inner and HintBox back at CardBox's end with
	 *                                       their generated slots (today's tree), Card centred with no padding again
	 *   SetTitleBlock(EyebrowText, TitleText: String, EFont: Object, ESize, ER, EG, EB, EA, TFont: Object, TSize, TR, TG,
	 *                 TB, TA, Left, Top, Gap: Float)   both texts, fonts (FontInfo(Font, Size)) and colours; TitleBlock's
	 *                                       Root slot padding (Left, Top), Title's top padding Gap; TitleBlock shown
	 *                                       (Lua collapses an empty eyebrow)
	 *   SetCardTop(Top, MaxHeight: Float)   Card's Root slot VAlign Top with Top padding; BodyBox's height MaxHeight (the
	 *                                       body's room under the card's fixed parts)
	 *   SetTabBar(Height, RuleR, RuleG, RuleB, RuleA, RuleH: Float)   TabArea's height, TabRule's colour and height (Lua
	 *                                       shows or collapses both)
	 *   ScrollIntoView(Widget: Widget)      Body.ScrollWidgetIntoView(Widget, no animation, into view)
	 *   SetScrollLook(...)                  the list's setter (UI design system story 2), on Body
	 * Design language story 2 (CAP-16, the window's zones; no new function: Lua drives these widgets' own setters): Card
	 * holds Overlay "CardStack" -> [SizeBox "FooterBox" (Collapsed; bottom, full width; Lua sets its height) -> VerticalBox
	 * "FooterCol" -> [Image "FooterRule" (the divider), Image "FooterFace" (fills)], CardBox]; TabArea holds Overlay
	 * "TabStack" -> [Image "TabFace" (fills), TabRow (centred)]. Lua tints the faces and rules from the theme (color.zone,
	 * color.divider) and sizes FooterBox to the footer's space (the hint bar and the help line).
	 */
	UWidgetBlueprint* BuildScreen(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sScreen"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		const FString NavFn = Core + TEXT("_OnNav");
		const FString NavUpFn = Core + TEXT("_OnNavUp"); // core story 38
		const FString BackdropFn = Core + TEXT("_OnBackdrop"); // core story 55
		CheckNames({TEXT("SetBackdrop"), TEXT("SetTag"), *NavFn, *NavUpFn, *BackdropFn, TEXT("SetCardBox"), TEXT("SetCardSolid"),
			TEXT("SetPanelMode"), TEXT("SetTitleBlock"), TEXT("SetCardTop"), TEXT("SetTabBar"), TEXT("ScrollIntoView"), TEXT("SetScrollLook"),
			TEXT("SetCardFlat")});

		UWidgetTree* T = WBP->WidgetTree;
		UOverlay* Root = T->ConstructWidget<UOverlay>(UOverlay::StaticClass(), TEXT("Root"));
		Root->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Root->bIsVariable = true;
		for (const EUINavigation D : {EUINavigation::Left, EUINavigation::Right, EUINavigation::Up, EUINavigation::Down,
		                              EUINavigation::Next, EUINavigation::Previous})
		{
			Root->SetNavigationRuleBase(D, EUINavigationRule::Stop);
		}
		T->RootWidget = Root;
		UBorder* Backdrop = T->ConstructWidget<UBorder>(UBorder::StaticClass(), TEXT("Backdrop"));
		Backdrop->SetBrushColor(FLinearColor(0.f, 0.f, 0.f, 0.85f));
		Backdrop->SetPadding(FMargin(0.f));
		Backdrop->SetVisibility(ESlateVisibility::Visible);
		Backdrop->bIsVariable = true;
		UOverlaySlot* BackSlot = CastChecked<UOverlaySlot>(Root->AddChild(Backdrop));
		BackSlot->SetHorizontalAlignment(HAlign_Fill);
		BackSlot->SetVerticalAlignment(VAlign_Fill);
		UBorder* Card = T->ConstructWidget<UBorder>(UBorder::StaticClass(), TEXT("Card"));
		Card->SetBrushColor(FLinearColor(0.012f, 0.016f, 0.020f, 0.92f));
		Card->SetPadding(FMargin(24.f));
		Card->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Card->SetClipping(EWidgetClipping::ClipToBounds); // core story 55: a fixed card clips what reaches past it
		Card->bIsVariable = true;
		UOverlaySlot* CardSlot = CastChecked<UOverlaySlot>(Root->AddChild(Card));
		CardSlot->SetHorizontalAlignment(HAlign_Center);
		CardSlot->SetVerticalAlignment(VAlign_Center);
		// Core story 55: the card holds a VerticalBox "CardBox": Inner first, then the key-hint bar (HintBox, collapsed
		// until a hint bar is made for the window).
		UVerticalBox* CardBox = T->ConstructWidget<UVerticalBox>(UVerticalBox::StaticClass(), TEXT("CardBox"));
		CardBox->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		CardBox->bIsVariable = true;
		// Design language story 2 (CAP-16): the card holds an Overlay "CardStack": the footer's face behind (SizeBox
		// "FooterBox", bottom of the card's inner area, full width, Collapsed; Lua sets its height to the footer's space) and
		// CardBox over it, so the face sits behind the help line and the hint bar without moving them.
		UOverlay* CardStack = T->ConstructWidget<UOverlay>(UOverlay::StaticClass(), TEXT("CardStack"));
		CardStack->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		CardStack->bIsVariable = true;
		UBorderSlot* BoxSlot = CastChecked<UBorderSlot>(Card->AddChild(CardStack));
		BoxSlot->SetPadding(FMargin(0.f));
		BoxSlot->SetHorizontalAlignment(HAlign_Fill);
		BoxSlot->SetVerticalAlignment(VAlign_Fill);
		USizeBox* FooterBox = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("FooterBox"));
		FooterBox->SetVisibility(ESlateVisibility::Collapsed);
		FooterBox->SetHeightOverride(1.f);
		FooterBox->bIsVariable = true;
		{
			UOverlaySlot* S = CastChecked<UOverlaySlot>(CardStack->AddChild(FooterBox));
			S->SetHorizontalAlignment(HAlign_Fill);
			S->SetVerticalAlignment(VAlign_Bottom);
		}
		UVerticalBox* FooterCol = T->ConstructWidget<UVerticalBox>(UVerticalBox::StaticClass(), TEXT("FooterCol"));
		FooterCol->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		{
			USizeBoxSlot* S = CastChecked<USizeBoxSlot>(FooterBox->AddChild(FooterCol));
			S->SetHorizontalAlignment(HAlign_Fill);
			S->SetVerticalAlignment(VAlign_Fill);
		}
		UImage* FooterRule = T->ConstructWidget<UImage>(UImage::StaticClass(), TEXT("FooterRule"));
		FooterRule->SetVisibility(ESlateVisibility::HitTestInvisible);
		UImage* FooterFace = T->ConstructWidget<UImage>(UImage::StaticClass(), TEXT("FooterFace"));
		FooterFace->SetVisibility(ESlateVisibility::HitTestInvisible);
		for (UImage* Img : {FooterRule, FooterFace})
		{
			FSlateBrush FlatBrush;
			FlatBrush.ImageSize = FVector2D(8.f, 1.f);
			Img->SetBrush(FlatBrush);
			Img->SetColorAndOpacity(FLinearColor(1.f, 1.f, 1.f, Img == FooterRule ? 0.18f : 0.08f));
			Img->bIsVariable = true;
			UVerticalBoxSlot* S = CastChecked<UVerticalBoxSlot>(FooterCol->AddChild(Img));
			S->SetPadding(FMargin(0.f));
			S->SetHorizontalAlignment(HAlign_Fill);
			if (Img == FooterFace)
			{
				S->SetSize(FSlateChildSize(ESlateSizeRule::Fill));
				S->SetVerticalAlignment(VAlign_Fill);
			}
			else
			{
				S->SetVerticalAlignment(VAlign_Top);
			}
		}
		// CardBox goes in over the face (Overlay children draw in order).
		{
			UOverlaySlot* S = CastChecked<UOverlaySlot>(CardStack->AddChild(CardBox));
			S->SetPadding(FMargin(0.f));
			S->SetHorizontalAlignment(HAlign_Fill);
			S->SetVerticalAlignment(VAlign_Fill);
		}
		// UI design system story 3: the panel's parts before Inner, each Collapsed (no space) until Lua shows it.
		USizeBox* TabArea = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("TabArea"));
		TabArea->SetVisibility(ESlateVisibility::Collapsed);
		TabArea->SetHeightOverride(78.f);
		TabArea->bIsVariable = true;
		{
			UVerticalBoxSlot* S = CastChecked<UVerticalBoxSlot>(CardBox->AddChild(TabArea));
			S->SetPadding(FMargin(0.f));
			S->SetHorizontalAlignment(HAlign_Fill);
			S->SetVerticalAlignment(VAlign_Fill);
		}
		// Design language story 2: TabArea holds an Overlay "TabStack": Image "TabFace" (the zone's face, fills it; Lua tints
		// it from the theme) behind TabRow (centred).
		UOverlay* TabStack = T->ConstructWidget<UOverlay>(UOverlay::StaticClass(), TEXT("TabStack"));
		TabStack->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		TabStack->bIsVariable = true;
		{
			USizeBoxSlot* S = CastChecked<USizeBoxSlot>(TabArea->AddChild(TabStack));
			S->SetHorizontalAlignment(HAlign_Fill);
			S->SetVerticalAlignment(VAlign_Fill);
		}
		UImage* TabFace = T->ConstructWidget<UImage>(UImage::StaticClass(), TEXT("TabFace"));
		TabFace->SetVisibility(ESlateVisibility::HitTestInvisible);
		{
			FSlateBrush FaceBrush;
			FaceBrush.ImageSize = FVector2D(8.f, 1.f);
			TabFace->SetBrush(FaceBrush);
		}
		TabFace->SetColorAndOpacity(FLinearColor(1.f, 1.f, 1.f, 0.08f));
		TabFace->bIsVariable = true;
		{
			UOverlaySlot* S = CastChecked<UOverlaySlot>(TabStack->AddChild(TabFace));
			S->SetHorizontalAlignment(HAlign_Fill);
			S->SetVerticalAlignment(VAlign_Fill);
		}
		UHorizontalBox* TabRow = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("TabRow"));
		TabRow->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		TabRow->bIsVariable = true;
		{
			UOverlaySlot* S = CastChecked<UOverlaySlot>(TabStack->AddChild(TabRow));
			S->SetHorizontalAlignment(HAlign_Center);
			S->SetVerticalAlignment(VAlign_Center);
		}
		UImage* TabRule = T->ConstructWidget<UImage>(UImage::StaticClass(), TEXT("TabRule"));
		TabRule->SetVisibility(ESlateVisibility::Collapsed);
		{
			FSlateBrush RuleBrush;
			RuleBrush.ImageSize = FVector2D(8.f, 1.f);
			TabRule->SetBrush(RuleBrush);
		}
		TabRule->SetColorAndOpacity(FLinearColor(1.f, 1.f, 1.f, 0.18f));
		TabRule->bIsVariable = true;
		{
			UVerticalBoxSlot* S = CastChecked<UVerticalBoxSlot>(CardBox->AddChild(TabRule));
			S->SetPadding(FMargin(0.f));
			S->SetHorizontalAlignment(HAlign_Fill);
			S->SetVerticalAlignment(VAlign_Top);
		}
		UVerticalBox* BannerArea = T->ConstructWidget<UVerticalBox>(UVerticalBox::StaticClass(), TEXT("BannerArea"));
		BannerArea->SetVisibility(ESlateVisibility::Collapsed);
		BannerArea->bIsVariable = true;
		{
			UVerticalBoxSlot* S = CastChecked<UVerticalBoxSlot>(CardBox->AddChild(BannerArea));
			S->SetPadding(FMargin(0.f));
			S->SetHorizontalAlignment(HAlign_Fill);
			S->SetVerticalAlignment(VAlign_Top);
		}
		USizeBox* BodyBox = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("BodyBox"));
		BodyBox->SetVisibility(ESlateVisibility::Collapsed);
		BodyBox->bIsVariable = true;
		{
			UVerticalBoxSlot* S = CastChecked<UVerticalBoxSlot>(CardBox->AddChild(BodyBox));
			S->SetPadding(FMargin(0.f));
			S->SetHorizontalAlignment(HAlign_Left);
			S->SetVerticalAlignment(VAlign_Top);
		}
		UScrollBox* Body = T->ConstructWidget<UScrollBox>(UScrollBox::StaticClass(), TEXT("Body"));
		Body->SetVisibility(ESlateVisibility::Visible); // the mouse wheel reaches it
		Body->SetOrientation(Orient_Vertical);
		Body->SetAlwaysShowScrollbar(false);            // the bar only when the content is taller than the body
		Body->bIsVariable = true;
		{
			USizeBoxSlot* S = CastChecked<USizeBoxSlot>(BodyBox->AddChild(Body));
			S->SetHorizontalAlignment(HAlign_Fill);
			S->SetVerticalAlignment(VAlign_Fill);
		}
		USizeBox* Inner = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("Inner"));
		Inner->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Inner->SetWidthOverride(320.f);
		Inner->SetHeightOverride(200.f);
		Inner->bIsVariable = true;
		UVerticalBoxSlot* InnerSlot = CastChecked<UVerticalBoxSlot>(CardBox->AddChild(Inner));
		InnerSlot->SetPadding(FMargin(0.f));
		InnerSlot->SetHorizontalAlignment(HAlign_Left);
		InnerSlot->SetVerticalAlignment(VAlign_Top);
		UCanvasPanel* Canvas = T->ConstructWidget<UCanvasPanel>(UCanvasPanel::StaticClass(), TEXT("Canvas"));
		Canvas->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Canvas->bIsVariable = true;
		USizeBoxSlot* CanvasSlot = CastChecked<USizeBoxSlot>(Inner->AddChild(Canvas));
		CanvasSlot->SetHorizontalAlignment(HAlign_Fill);
		CanvasSlot->SetVerticalAlignment(VAlign_Fill);
		// Core story 55: the key-hint bar, the card's full width under Inner: SizeBox "HintBox" (height 40, 8 above it;
		// Collapsed) -> VerticalBox -> [Image "HintRule" (a 1-unit rule), HorizontalBox "HintRow" -> [HorizontalBox
		// "HintLeft" (Fill: the hints, left to right), HorizontalBox "HintRight" (Auto: B BACK)]].
		USizeBox* HintBox = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("HintBox"));
		HintBox->SetVisibility(ESlateVisibility::Collapsed);
		HintBox->SetHeightOverride(40.f);
		HintBox->bIsVariable = true;
		UVerticalBoxSlot* HintSlot = CastChecked<UVerticalBoxSlot>(CardBox->AddChild(HintBox));
		HintSlot->SetPadding(FMargin(0.f, 8.f, 0.f, 0.f));
		HintSlot->SetHorizontalAlignment(HAlign_Fill);
		HintSlot->SetVerticalAlignment(VAlign_Fill);
		UVerticalBox* HintCol = T->ConstructWidget<UVerticalBox>(UVerticalBox::StaticClass(), TEXT("HintCol"));
		HintCol->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		USizeBoxSlot* ColSlot = CastChecked<USizeBoxSlot>(HintBox->AddChild(HintCol));
		ColSlot->SetHorizontalAlignment(HAlign_Fill);
		ColSlot->SetVerticalAlignment(VAlign_Fill);
		UImage* HintRule = T->ConstructWidget<UImage>(UImage::StaticClass(), TEXT("HintRule"));
		HintRule->SetVisibility(ESlateVisibility::HitTestInvisible);
		{
			FSlateBrush RuleBrush;
			RuleBrush.ImageSize = FVector2D(8.f, 1.f);
			HintRule->SetBrush(RuleBrush);
		}
		HintRule->SetColorAndOpacity(FLinearColor(1.f, 1.f, 1.f, 0.18f));
		HintRule->bIsVariable = true;
		UVerticalBoxSlot* RuleSlot = CastChecked<UVerticalBoxSlot>(HintCol->AddChild(HintRule));
		RuleSlot->SetHorizontalAlignment(HAlign_Fill);
		RuleSlot->SetVerticalAlignment(VAlign_Top);
		UHorizontalBox* HintRow = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("HintRow"));
		HintRow->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		UVerticalBoxSlot* RowSlot = CastChecked<UVerticalBoxSlot>(HintCol->AddChild(HintRow));
		RowSlot->SetSize(FSlateChildSize(ESlateSizeRule::Fill));
		RowSlot->SetHorizontalAlignment(HAlign_Fill);
		RowSlot->SetVerticalAlignment(VAlign_Fill);
		UHorizontalBox* HintLeft = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("HintLeft"));
		UHorizontalBox* HintRight = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("HintRight"));
		for (UHorizontalBox* Side : {HintLeft, HintRight})
		{
			Side->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
			Side->bIsVariable = true;
			UHorizontalBoxSlot* S = CastChecked<UHorizontalBoxSlot>(HintRow->AddChild(Side));
			S->SetSize(FSlateChildSize(Side == HintLeft ? ESlateSizeRule::Fill : ESlateSizeRule::Automatic));
			S->SetHorizontalAlignment(Side == HintLeft ? HAlign_Left : HAlign_Right);
			S->SetVerticalAlignment(VAlign_Center);
		}
		// UI design system story 3: the title block, outside the card at the screen's top left (Lua sets its padding).
		UVerticalBox* TitleBlock = T->ConstructWidget<UVerticalBox>(UVerticalBox::StaticClass(), TEXT("TitleBlock"));
		TitleBlock->SetVisibility(ESlateVisibility::Collapsed);
		TitleBlock->bIsVariable = true;
		{
			UOverlaySlot* S = CastChecked<UOverlaySlot>(Root->AddChild(TitleBlock));
			S->SetHorizontalAlignment(HAlign_Left);
			S->SetVerticalAlignment(VAlign_Top);
		}
		for (const TCHAR* N : {TEXT("Eyebrow"), TEXT("Title")})
		{
			UTextBlock* Tx = T->ConstructWidget<UTextBlock>(UTextBlock::StaticClass(), N);
			Tx->SetVisibility(ESlateVisibility::HitTestInvisible);
			Tx->bIsVariable = true;
			UVerticalBoxSlot* S = CastChecked<UVerticalBoxSlot>(TitleBlock->AddChild(Tx));
			S->SetHorizontalAlignment(HAlign_Left);
			S->SetVerticalAlignment(VAlign_Top);
		}
		for (const TCHAR* W : {TEXT("CardStack"), TEXT("FooterBox"), TEXT("FooterCol"), TEXT("FooterRule"), TEXT("FooterFace"),
		                       TEXT("TabStack"), TEXT("TabFace"), // design language story 2: the zone faces
		                       TEXT("Root"), TEXT("Backdrop"), TEXT("Card"), TEXT("CardBox"), TEXT("Inner"), TEXT("Canvas"), TEXT("HintBox"),
		                       TEXT("HintCol"), TEXT("HintRule"), TEXT("HintRow"), TEXT("HintLeft"), TEXT("HintRight"),
		                       TEXT("TabArea"), TEXT("TabRow"), TEXT("TabRule"), TEXT("BannerArea"), TEXT("BodyBox"), TEXT("Body"),
		                       TEXT("TitleBlock"), TEXT("Eyebrow"), TEXT("Title")}) WBP->OnVariableAdded(W);
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("NavDir"), IntT(), TEXT("7"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("NavAction"), IntT(), TEXT("3"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("NavHandled"), BoolT(), TEXT("false"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("NavKey"), IntT(), TEXT("0")); // UI-18: the window's action key
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("NavCount"), IntT(), TEXT("0"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("NavUpCount"), IntT(), TEXT("0"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("BackdropCount"), IntT(), TEXT("0")); // core story 55
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("BackdropHandled"), BoolT(), TEXT("false"));

		FFunc SetBackdrop = AddFunction(WBP, TEXT("SetBackdrop"), {{TEXT("R"), RealT()}, {TEXT("G"), RealT()}, {TEXT("B"), RealT()}, {TEXT("A"), RealT()}}, {});
		FFunc SetTag = AddTag(WBP);
		FFunc OnNav = AddFunction(WBP, FName(NavFn), {}, {});
		FFunc OnNavUp = AddFunction(WBP, FName(NavUpFn), {}, {});
		FFunc OnBackdrop = AddFunction(WBP, FName(BackdropFn), {}, {});
		// UI design system story 2 (G2): the card's material, or its solid brush back.
		FFunc SetCardBox = AddFunction(WBP, TEXT("SetCardBox"), {{TEXT("Material"), ObjT(UMaterialInterface::StaticClass())},
			{TEXT("R"), RealT()}, {TEXT("G"), RealT()}, {TEXT("B"), RealT()}, {TEXT("A"), RealT()}, {TEXT("SizeX"), RealT()},
			{TEXT("SizeY"), RealT()}, {TEXT("Margin"), RealT()}}, {});
		FFunc SetCardSolid = AddFunction(WBP, TEXT("SetCardSolid"), {{TEXT("R"), RealT()}, {TEXT("G"), RealT()}, {TEXT("B"), RealT()},
			{TEXT("A"), RealT()}}, {});
		// UI design system story 9: a flat card in a frame (the nucleus drop-down list and confirm dialog).
		FFunc SetCardFlat = AddFunction(WBP, TEXT("SetCardFlat"), {{TEXT("FR"), RealT()}, {TEXT("FG"), RealT()}, {TEXT("FB"), RealT()},
			{TEXT("FA"), RealT()}, {TEXT("OR"), RealT()}, {TEXT("OG"), RealT()}, {TEXT("OB"), RealT()}, {TEXT("OA"), RealT()}, {TEXT("OW"), RealT()}}, {});
		// UI design system story 3: the standard panel's setters.
		FFunc SetPanelMode = AddFunction(WBP, TEXT("SetPanelMode"), {{TEXT("On"), BoolT()}}, {});
		FFunc SetTitleBlock = AddFunction(WBP, TEXT("SetTitleBlock"), {{TEXT("EyebrowText"), StrT()}, {TEXT("TitleText"), StrT()},
			{TEXT("EFont"), ObjT(UObject::StaticClass())}, {TEXT("ESize"), RealT()}, {TEXT("ER"), RealT()}, {TEXT("EG"), RealT()}, {TEXT("EB"), RealT()},
			{TEXT("EA"), RealT()}, {TEXT("TFont"), ObjT(UObject::StaticClass())}, {TEXT("TSize"), RealT()}, {TEXT("TR"), RealT()}, {TEXT("TG"), RealT()},
			{TEXT("TB"), RealT()}, {TEXT("TA"), RealT()}, {TEXT("Left"), RealT()}, {TEXT("Top"), RealT()}, {TEXT("Gap"), RealT()}}, {});
		FFunc SetCardTop = AddFunction(WBP, TEXT("SetCardTop"), {{TEXT("Top"), RealT()}, {TEXT("MaxHeight"), RealT()}}, {});
		FFunc SetTabBar = AddFunction(WBP, TEXT("SetTabBar"), {{TEXT("Height"), RealT()}, {TEXT("RuleR"), RealT()}, {TEXT("RuleG"), RealT()},
			{TEXT("RuleB"), RealT()}, {TEXT("RuleA"), RealT()}, {TEXT("RuleH"), RealT()}}, {});
		FFunc ScrollIntoView = AddFunction(WBP, TEXT("ScrollIntoView"), {{TEXT("Widget"), ObjT(UWidget::StaticClass())}}, {});
		FFunc SetBodyScroll = AddScrollLook(WBP);
		if (!Compile(WBP)) return nullptr;
		FillTag(WBP, SetTag);
		FillScrollLook(WBP, SetBodyScroll, TEXT("Body"));
		{
			// SetPanelMode(On). On: Inner.RemoveFromParent, Body.AddChild(Inner), BodyBox SelfHitTestInvisible. Off: the
			// panel's parts Collapsed, HintBox and Inner taken out and added back to CardBox (Inner, then HintBox: today's
			// tree) with their generated slots, Card's Root slot centred with no padding.
			FGraph G(WBP, SetPanelMode.G);
			UK2Node_IfThenElse* Br = G.Branch();
			G.Link(SetPanelMode.Entry, TEXT("On"), Br, UEdGraphSchema_K2::PN_Condition);
			G.Chain({SetPanelMode.Entry, Br});
			auto Remove = [&](const TCHAR* Var)
			{
				UK2Node_CallFunction* N = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, RemoveFromParent));
				G.Link(G.Get(Var), Var, N, PN_Self);
				return N;
			};
			auto Vis = [&](const TCHAR* Var, const TCHAR* V)
			{
				UK2Node_CallFunction* N = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, SetVisibility));
				G.Link(G.Get(Var), Var, N, PN_Self);
				G.Default(N, TEXT("InVisibility"), V);
				return N;
			};
			// On
			UK2Node_CallFunction* OutInner = Remove(TEXT("Inner"));
			UK2Node_CallFunction* Into = G.Call(UPanelWidget::StaticClass(), FName(TEXT("AddChild")));
			G.Link(G.Get(TEXT("Body")), TEXT("Body"), Into, PN_Self);
			G.Link(G.Get(TEXT("Inner")), TEXT("Inner"), Into, TEXT("Content"));
			UK2Node_CallFunction* ShowBody = Vis(TEXT("BodyBox"), TEXT("SelfHitTestInvisible"));
			G.Link(Br, UEdGraphSchema_K2::PN_Then, OutInner, PN_Exec);
			G.Chain({OutInner, Into, ShowBody});
			// Off
			TArray<UEdGraphNode*> Off;
			for (const TCHAR* Part : {TEXT("BodyBox"), TEXT("TitleBlock"), TEXT("TabArea"), TEXT("TabRule"), TEXT("BannerArea")}) Off.Add(Vis(Part, TEXT("Collapsed")));
			Off.Add(Remove(TEXT("HintBox")));
			Off.Add(Remove(TEXT("Inner")));
			auto AddBack = [&](const TCHAR* Var, float Top, const TCHAR* HAlign, const TCHAR* VAlign)
			{
				UK2Node_CallFunction* Add = G.Call(UVerticalBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(UVerticalBox, AddChildToVerticalBox));
				G.Link(G.Get(TEXT("CardBox")), TEXT("CardBox"), Add, PN_Self);
				G.Link(G.Get(Var), Var, Add, TEXT("Content"));
				UK2Node_CallFunction* Pad = G.Call(UVerticalBoxSlot::StaticClass(), GET_FUNCTION_NAME_CHECKED(UVerticalBoxSlot, SetPadding));
				G.Link(Add, PN_Ret, Pad, PN_Self);
				G.Default(Pad, TEXT("InPadding"), FString::Printf(TEXT("(Left=0.000000,Top=%f,Right=0.000000,Bottom=0.000000)"), Top));
				UK2Node_CallFunction* HA = G.Call(UVerticalBoxSlot::StaticClass(), GET_FUNCTION_NAME_CHECKED(UVerticalBoxSlot, SetHorizontalAlignment));
				G.Link(Add, PN_Ret, HA, PN_Self);
				G.Default(HA, TEXT("InHorizontalAlignment"), HAlign);
				UK2Node_CallFunction* VA = G.Call(UVerticalBoxSlot::StaticClass(), GET_FUNCTION_NAME_CHECKED(UVerticalBoxSlot, SetVerticalAlignment));
				G.Link(Add, PN_Ret, VA, PN_Self);
				G.Default(VA, TEXT("InVerticalAlignment"), VAlign);
				Off.Append({Add, Pad, HA, VA});
			};
			AddBack(TEXT("Inner"), 0.f, TEXT("HAlign_Left"), TEXT("VAlign_Top"));
			AddBack(TEXT("HintBox"), 8.f, TEXT("HAlign_Fill"), TEXT("VAlign_Fill"));
			UK2Node_CallFunction* OffSlot = G.Call(UWidgetLayoutLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidgetLayoutLibrary, SlotAsOverlaySlot));
			G.Link(G.Get(TEXT("Card")), TEXT("Card"), OffSlot, TEXT("Widget"));
			UK2Node_CallFunction* CardV = G.Call(UOverlaySlot::StaticClass(), GET_FUNCTION_NAME_CHECKED(UOverlaySlot, SetVerticalAlignment));
			G.Link(OffSlot, PN_Ret, CardV, PN_Self);
			G.Default(CardV, TEXT("InVerticalAlignment"), TEXT("VAlign_Center"));
			UK2Node_CallFunction* CardP = G.Call(UOverlaySlot::StaticClass(), GET_FUNCTION_NAME_CHECKED(UOverlaySlot, SetPadding));
			G.Link(OffSlot, PN_Ret, CardP, PN_Self);
			G.Default(CardP, TEXT("InPadding"), TEXT("(Left=0.000000,Top=0.000000,Right=0.000000,Bottom=0.000000)"));
			Off.Append({CardV, CardP});
			G.Link(Br, UEdGraphSchema_K2::PN_Else, Off[0], PN_Exec);
			for (int32 i = 1; i < Off.Num(); ++i) G.Link(Off[i - 1], PN_Then, Off[i], PN_Exec);
		}
		{
			// SetTitleBlock(...): the Eyebrow's and the Title's texts, fonts (FontInfo(Font, Size)) and colours; TitleBlock's
			// Root slot padding (Left, Top, 0, 0); Title's slot top padding Gap; TitleBlock HitTestInvisible.
			FGraph G(WBP, SetTitleBlock.G);
			TArray<UEdGraphNode*> Seq = {SetTitleBlock.Entry};
			UK2Node_CallFunction* Zero = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Conv_IntToDouble));
			G.Default(Zero, TEXT("InInt"), TEXT("0"));
			for (const bool bEyebrow : {true, false})
			{
				const TCHAR* Var = bEyebrow ? TEXT("Eyebrow") : TEXT("Title");
				const FString P = bEyebrow ? TEXT("E") : TEXT("T");
				UK2Node_CallFunction* ToText = G.Call(UKismetTextLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetTextLibrary, Conv_StringToText));
				G.Link(SetTitleBlock.Entry, bEyebrow ? TEXT("EyebrowText") : TEXT("TitleText"), ToText, TEXT("InString"));
				UK2Node_CallFunction* SetT = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetText));
				G.Link(G.Get(Var), Var, SetT, PN_Self);
				G.Link(ToText, PN_Ret, SetT, TEXT("InText"));
				UK2Node_CallFunction* SetF = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetFont));
				G.Link(G.Get(Var), Var, SetF, PN_Self);
				G.Link(FontInfoOf(G, G.Pin(SetTitleBlock.Entry, FName(P + TEXT("Font"))), G.Pin(SetTitleBlock.Entry, FName(P + TEXT("Size")))), G.Pin(SetF, TEXT("InFontInfo")));
				UK2Node_CallFunction* SetC = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetColorAndOpacity));
				G.Link(G.Get(Var), Var, SetC, PN_Self);
				G.Link(SlateColorOf(G, G.Pin(ColorFrom(G, SetTitleBlock.Entry, P), PN_Ret)), G.Pin(SetC, TEXT("InColorAndOpacity")));
				Seq.Append({SetT, SetF, SetC});
			}
			UK2Node_CallFunction* BlockSlot = G.Call(UWidgetLayoutLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidgetLayoutLibrary, SlotAsOverlaySlot));
			G.Link(G.Get(TEXT("TitleBlock")), TEXT("TitleBlock"), BlockSlot, TEXT("Widget"));
			UK2Node_CallFunction* BlockPad = G.Call(UOverlaySlot::StaticClass(), GET_FUNCTION_NAME_CHECKED(UOverlaySlot, SetPadding));
			G.Link(BlockSlot, PN_Ret, BlockPad, PN_Self);
			G.Link(MarginOf(G, G.Pin(SetTitleBlock.Entry, TEXT("Left")), G.Pin(SetTitleBlock.Entry, TEXT("Top")), G.Pin(Zero, PN_Ret), G.Pin(Zero, PN_Ret)),
				G.Pin(BlockPad, TEXT("InPadding")));
			UK2Node_CallFunction* TitleSlot = G.Call(UWidgetLayoutLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidgetLayoutLibrary, SlotAsVerticalBoxSlot));
			G.Link(G.Get(TEXT("Title")), TEXT("Title"), TitleSlot, TEXT("Widget"));
			UK2Node_CallFunction* TitlePad = G.Call(UVerticalBoxSlot::StaticClass(), GET_FUNCTION_NAME_CHECKED(UVerticalBoxSlot, SetPadding));
			G.Link(TitleSlot, PN_Ret, TitlePad, PN_Self);
			G.Link(MarginOf(G, G.Pin(Zero, PN_Ret), G.Pin(SetTitleBlock.Entry, TEXT("Gap")), G.Pin(Zero, PN_Ret), G.Pin(Zero, PN_Ret)), G.Pin(TitlePad, TEXT("InPadding")));
			UK2Node_CallFunction* Show = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, SetVisibility));
			G.Link(G.Get(TEXT("TitleBlock")), TEXT("TitleBlock"), Show, PN_Self);
			G.Default(Show, TEXT("InVisibility"), TEXT("HitTestInvisible"));
			Seq.Append({BlockPad, TitlePad, Show});
			for (int32 i = 1; i < Seq.Num(); ++i) G.Link(Seq[i - 1], PN_Then, Seq[i], PN_Exec);
		}
		{
			// SetCardTop(Top, MaxHeight): Card's Root slot VAlign Top, padding (0, Top, 0, 0); BodyBox's height MaxHeight.
			FGraph G(WBP, SetCardTop.G);
			UK2Node_CallFunction* Zero = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Conv_IntToDouble));
			G.Default(Zero, TEXT("InInt"), TEXT("0"));
			UK2Node_CallFunction* TopSlot = G.Call(UWidgetLayoutLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidgetLayoutLibrary, SlotAsOverlaySlot));
			G.Link(G.Get(TEXT("Card")), TEXT("Card"), TopSlot, TEXT("Widget"));
			UK2Node_CallFunction* CardV = G.Call(UOverlaySlot::StaticClass(), GET_FUNCTION_NAME_CHECKED(UOverlaySlot, SetVerticalAlignment));
			G.Link(TopSlot, PN_Ret, CardV, PN_Self);
			G.Default(CardV, TEXT("InVerticalAlignment"), TEXT("VAlign_Top"));
			UK2Node_CallFunction* CardP = G.Call(UOverlaySlot::StaticClass(), GET_FUNCTION_NAME_CHECKED(UOverlaySlot, SetPadding));
			G.Link(TopSlot, PN_Ret, CardP, PN_Self);
			G.Link(MarginOf(G, G.Pin(Zero, PN_Ret), G.Pin(SetCardTop.Entry, TEXT("Top")), G.Pin(Zero, PN_Ret), G.Pin(Zero, PN_Ret)), G.Pin(CardP, TEXT("InPadding")));
			UK2Node_CallFunction* SetH = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, SetHeightOverride));
			G.Link(G.Get(TEXT("BodyBox")), TEXT("BodyBox"), SetH, PN_Self);
			G.Link(SetCardTop.Entry, TEXT("MaxHeight"), SetH, TEXT("InHeightOverride"));
			G.Chain({SetCardTop.Entry, CardV, CardP, SetH});
		}
		{
			// SetTabBar(Height, RuleR, RuleG, RuleB, RuleA, RuleH): TabArea's height; TabRule's colour and desired size (8 x RuleH).
			FGraph G(WBP, SetTabBar.G);
			UK2Node_CallFunction* SetH = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, SetHeightOverride));
			G.Link(G.Get(TEXT("TabArea")), TEXT("TabArea"), SetH, PN_Self);
			G.Link(SetTabBar.Entry, TEXT("Height"), SetH, TEXT("InHeightOverride"));
			UK2Node_CallFunction* SetC = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetColorAndOpacity));
			G.Link(G.Get(TEXT("TabRule")), TEXT("TabRule"), SetC, PN_Self);
			G.Link(ColorFrom(G, SetTabBar.Entry, TEXT("Rule")), PN_Ret, SetC, TEXT("InColorAndOpacity"));
			UK2Node_CallFunction* Eight = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Conv_IntToDouble));
			G.Default(Eight, TEXT("InInt"), TEXT("8"));
			UK2Node_CallFunction* SetS = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetDesiredSizeOverride));
			G.Link(G.Get(TEXT("TabRule")), TEXT("TabRule"), SetS, PN_Self);
			G.Link(Vec2Of(G, G.Pin(Eight, PN_Ret), G.Pin(SetTabBar.Entry, TEXT("RuleH"))), G.Pin(SetS, TEXT("DesiredSize")));
			G.Chain({SetTabBar.Entry, SetH, SetC, SetS});
		}
		{
			// ScrollIntoView(Widget): Body.ScrollWidgetIntoView(Widget, false, IntoView, 0).
			FGraph G(WBP, ScrollIntoView.G);
			UK2Node_CallFunction* Sc = G.Call(UScrollBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(UScrollBox, ScrollWidgetIntoView));
			G.Link(G.Get(TEXT("Body")), TEXT("Body"), Sc, PN_Self);
			G.Link(ScrollIntoView.Entry, TEXT("Widget"), Sc, TEXT("WidgetToFind"));
			G.Default(Sc, TEXT("AnimateScroll"), TEXT("false"));
			G.Chain({ScrollIntoView.Entry, Sc});
		}
		FillCounter(WBP, OnNav, TEXT("NavCount"));
		FillCounter(WBP, OnNavUp, TEXT("NavUpCount"));
		FillCounter(WBP, OnBackdrop, TEXT("BackdropCount"));
		for (const bool bBox : {true, false})
		{
			// SetCardBox(Material, R, G, B, A, SizeX, SizeY, Margin): Card.SetBrush(the material as a Box of SizeX x
			// SizeY, Margin on every side), Card.SetBrushColor((R, G, B, A)) (its tint). SetCardSolid(R, G, B, A):
			// Card.SetBrush(a default brush: the solid quad Card starts with), Card.SetBrushColor((R, G, B, A)).
			const FFunc& Fn = bBox ? SetCardBox : SetCardSolid;
			FGraph G(WBP, Fn.G);
			UK2Node_VariableGet* GetCard = G.Get(TEXT("Card"));
			UEdGraphPin* Brush = bBox
				? BoxBrushOf(G, G.Pin(Fn.Entry, TEXT("Material")), G.Pin(Fn.Entry, TEXT("SizeX")), G.Pin(Fn.Entry, TEXT("SizeY")), G.Pin(Fn.Entry, TEXT("Margin")))
				: BrushOf(G, {}, {});
			UK2Node_CallFunction* SetBrush = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetBrush));
			G.Link(GetCard, TEXT("Card"), SetBrush, PN_Self);
			G.Link(Brush, G.Pin(SetBrush, TEXT("InBrush")));
			UK2Node_CallFunction* SetColor = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetBrushColor));
			G.Link(GetCard, TEXT("Card"), SetColor, PN_Self);
			G.Link(ColorFrom(G, Fn.Entry, TEXT("")), PN_Ret, SetColor, TEXT("InBrushColor"));
			G.Chain({Fn.Entry, SetBrush, SetColor});
		}
		{
			// UI design system story 9: SetCardFlat(F, O, OW): Card.SetBrush(a flat RoundedBox of F with the outline O at OW,
			// radius 0), Card.SetBrushColor(white).
			FGraph G(WBP, SetCardFlat.G);
			UK2Node_VariableGet* GetCard = G.Get(TEXT("Card"));
			UEdGraphPin* Brush = FlatBrushOf(G, ColorPin(G, SetCardFlat.Entry, TEXT("F")), ColorPin(G, SetCardFlat.Entry, TEXT("O")),
				G.Pin(SetCardFlat.Entry, TEXT("OW")), nullptr);
			UK2Node_CallFunction* SetBrush = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetBrush));
			G.Link(GetCard, TEXT("Card"), SetBrush, PN_Self);
			G.Link(Brush, G.Pin(SetBrush, TEXT("InBrush")));
			UK2Node_CallFunction* SetColor = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetBrushColor));
			G.Link(GetCard, TEXT("Card"), SetColor, PN_Self);
			G.Link(ConstColor(G, 1.f, 1.f, 1.f, 1.f), PN_Ret, SetColor, TEXT("InBrushColor"));
			G.Chain({SetCardFlat.Entry, SetBrush, SetColor});
		}
		{
			FGraph G(WBP, SetBackdrop.G);
			UK2Node_VariableGet* GetBd = G.Get(TEXT("Backdrop"));
			UK2Node_CallFunction* Make = ColorFrom(G, SetBackdrop.Entry, TEXT(""));
			UK2Node_CallFunction* Set = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetBrushColor));
			G.Link(GetBd, TEXT("Backdrop"), Set, PN_Self);
			G.Link(Make, PN_Ret, Set, TEXT("InBrushColor"));
			G.Chain({SetBackdrop.Entry, Set});
		}
		if (!AddKeyDown(WBP, FName(NavFn))) return nullptr;
		if (!AddKeyDown(WBP, FName(NavUpFn), TEXT("OnKeyUp"))) return nullptr; // core story 38: a held row's drop
		{
			// Core story 55: OnMouseButtonDown -> the left button outside the card ? (BackdropHandled = false,
			// <Core>_OnBackdrop(), BackdropHandled ? Handled : Unhandled) : Unhandled.
			UEdGraph* Gr = nullptr;
			UK2Node_FunctionEntry* Entry = nullptr;
			UK2Node_FunctionResult* Yes = nullptr;
			if (!OverrideGraph(WBP, TEXT("OnMouseButtonDown"), Gr, Entry, Yes)) return nullptr;
			FGraph G(WBP, Gr);
			G.X = 400;
			UEdGraphPin* Ev = G.Pin(Entry, TEXT("MouseEvent"));
			UK2Node_CallFunction* Btn = G.Call(UKismetInputLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetInputLibrary, PointerEvent_GetEffectingButton));
			G.Link(Ev, G.Pin(Btn, TEXT("Input")));
			UK2Node_CallFunction* Left = KeyIs(G, G.Pin(Btn, PN_Ret), EKeys::LeftMouseButton);
			UK2Node_VariableGet* GetCard = G.Get(TEXT("Card"));
			UK2Node_CallFunction* Geo = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, GetCachedGeometry));
			G.Link(GetCard, TEXT("Card"), Geo, PN_Self);
			UK2Node_CallFunction* Pos = G.Call(UKismetInputLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetInputLibrary, PointerEvent_GetScreenSpacePosition));
			G.Link(Ev, G.Pin(Pos, TEXT("Input")));
			UK2Node_CallFunction* Under = G.Call(USlateBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(USlateBlueprintLibrary, IsUnderLocation));
			G.Link(G.Pin(Geo, PN_Ret), G.Pin(Under, TEXT("Geometry")));
			G.Link(G.Pin(Pos, PN_Ret), G.Pin(Under, TEXT("AbsoluteCoordinate")));
			UK2Node_CallFunction* Outside = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Not_PreBool));
			G.Link(Under, PN_Ret, Outside, TEXT("A"));
			UK2Node_CallFunction* And = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, BooleanAND));
			G.Link(Left, PN_Ret, And, TEXT("A"));
			G.Link(Outside, PN_Ret, And, TEXT("B"));
			UK2Node_IfThenElse* Br = G.Branch();
			G.Link(And, PN_Ret, Br, UEdGraphSchema_K2::PN_Condition);
			UK2Node_VariableSet* SetH = G.Set(TEXT("BackdropHandled"));
			G.Default(SetH, TEXT("BackdropHandled"), TEXT("false"));
			UK2Node_CallFunction* Call = G.CallSelf(FName(BackdropFn));
			UK2Node_VariableGet* GetH = G.Get(TEXT("BackdropHandled"));
			UK2Node_IfThenElse* Br2 = G.Branch();
			G.Link(GetH, TEXT("BackdropHandled"), Br2, UEdGraphSchema_K2::PN_Condition);
			G.Chain({Entry, Br});
			G.Link(Br, UEdGraphSchema_K2::PN_Then, SetH, PN_Exec);
			G.Chain({SetH, Call, Br2});
			UK2Node_CallFunction* H = G.Call(UWidgetBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidgetBlueprintLibrary, Handled));
			G.Place(Yes);
			G.Link(Br2, UEdGraphSchema_K2::PN_Then, Yes, PN_Exec);
			G.Link(H, PN_Ret, Yes, PN_Ret);
			UK2Node_FunctionResult* No = ExtraResult(G, Yes);
			UK2Node_CallFunction* U = G.Call(UWidgetBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidgetBlueprintLibrary, Unhandled));
			G.Link(Br, UEdGraphSchema_K2::PN_Else, No, PN_Exec);
			G.Link(U, PN_Ret, No, PN_Ret);
			UK2Node_FunctionResult* No2 = ExtraResult(G, Yes);
			UK2Node_CallFunction* U2 = G.Call(UWidgetBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidgetBlueprintLibrary, Unhandled));
			G.Link(Br2, UEdGraphSchema_K2::PN_Else, No2, PN_Exec);
			G.Link(U2, PN_Ret, No2, PN_Ret);
		}
		if (!Compile(WBP)) return nullptr;
		UUserWidget* CDO = CastChecked<UUserWidget>(WBP->GeneratedClass->GetDefaultObject());
		CDO->SetIsFocusable(true);
		CDO->MarkPackageDirty();
		const bool bOwnKeyDown = WBP->GeneratedClass->FindFunctionByName(TEXT("OnPreviewKeyDown"), EIncludeSuperFlag::ExcludeSuper) != nullptr;
		const bool bOwnKeyUp = WBP->GeneratedClass->FindFunctionByName(TEXT("OnKeyUp"), EIncludeSuperFlag::ExcludeSuper) != nullptr;
		const bool bOwnNavUp = WBP->GeneratedClass->FindFunctionByName(FName(NavUpFn), EIncludeSuperFlag::ExcludeSuper) != nullptr;
		UE_LOG(LogCoreGen, Display, TEXT("SCREEN %s class default focusable=%s OnPreviewKeyDown override=%s OnKeyUp override=%s %s=%s"), *WBP->GetPathName(),
			CDO->IsFocusable() ? TEXT("true") : TEXT("false"), bOwnKeyDown ? TEXT("true") : TEXT("false"), bOwnKeyUp ? TEXT("true") : TEXT("false"),
			*NavUpFn, bOwnNavUp ? TEXT("true") : TEXT("false"));
		if (!bOwnKeyDown) { UE_LOG(LogCoreGen, Error, TEXT("SCREEN: the OnPreviewKeyDown override did not compile into the class")); return nullptr; }
		if (!bOwnKeyUp || !bOwnNavUp) { UE_LOG(LogCoreGen, Error, TEXT("SCREEN: the OnKeyUp override or %s did not compile into the class"), *NavUpFn); return nullptr; }
		// Core story 55: the backdrop click override and its counter.
		const bool bOwnDown = WBP->GeneratedClass->FindFunctionByName(TEXT("OnMouseButtonDown"), EIncludeSuperFlag::ExcludeSuper) != nullptr;
		const bool bOwnBackdrop = WBP->GeneratedClass->FindFunctionByName(FName(BackdropFn), EIncludeSuperFlag::ExcludeSuper) != nullptr;
		UE_LOG(LogCoreGen, Display, TEXT("SCREEN %s OnMouseButtonDown override=%s %s=%s"), *WBP->GetPathName(),
			bOwnDown ? TEXT("true") : TEXT("false"), *BackdropFn, bOwnBackdrop ? TEXT("true") : TEXT("false"));
		if (!bOwnDown || !bOwnBackdrop) { UE_LOG(LogCoreGen, Error, TEXT("SCREEN: the OnMouseButtonDown override or %s did not compile into the class"), *BackdropFn); return nullptr; }
		if (!Save(WBP)) return nullptr;
		return WBP;
	}

	// ---------------------------------------------------------------- Mod Manager story 4 (core 0.10.0): controls

	/** A solid brush of one colour (no resource: Slate draws a quad of the tint), optionally of a fixed image size. */
	FSlateBrush SolidBrush(const FLinearColor& C, FVector2D Size = FVector2D::ZeroVector)
	{
		FSlateBrush B;
		B.TintColor = FSlateColor(C);
		if (!Size.IsZero()) B.ImageSize = Size;
		return B;
	}

	/**
	 * A component bound event on one of the widget's variables (Var, of WidgetClass) for its multicast delegate
	 * DelegateName, placed in the event graph; returns the event node (its exec out is "then", its parameters outputs).
	 */
	UK2Node_ComponentBoundEvent* BindEvent(UWidgetBlueprint* WBP, UEdGraph* EG, FGraph& G, FName Var, UClass* WidgetClass, FName DelegateName)
	{
		FObjectProperty* Prop = FindFProperty<FObjectProperty>(WBP->SkeletonGeneratedClass, Var);
		FMulticastDelegateProperty* Delegate = FindFProperty<FMulticastDelegateProperty>(WidgetClass, DelegateName);
		checkf(Prop && Delegate, TEXT("No %s.%s to bind"), *Var.ToString(), *DelegateName.ToString());
		FGraphNodeCreator<UK2Node_ComponentBoundEvent> C(*EG);
		UK2Node_ComponentBoundEvent* Bound = C.CreateNode(false);
		Bound->InitializeComponentBoundEventParams(Prop, Delegate);
		G.Place(Bound);
		C.Finalize();
		return Bound;
	}


	/** The choice's arrow buttons: no face, a faint light on hover and press (the game's picker has bare arrows). */
	FButtonStyle ArrowStyle()
	{
		FButtonStyle S;
		S.SetNormal(SolidBrush(FLinearColor(1.f, 1.f, 1.f, 0.f)));
		S.SetDisabled(SolidBrush(FLinearColor(1.f, 1.f, 1.f, 0.f)));
		S.SetHovered(SolidBrush(FLinearColor(1.f, 1.f, 1.f, 0.10f)));
		S.SetPressed(SolidBrush(FLinearColor(1.f, 1.f, 1.f, 0.18f)));
		S.SetNormalPadding(FMargin(10.f, 2.f));
		S.SetPressedPadding(FMargin(10.f, 2.f));
		return S;
	}

	/** A TextBlock in the generator's plain look (white, size 18, centred, no hit test). */
	UTextBlock* PlainText(UWidgetTree* T, const TCHAR* Name, const TCHAR* Text)
	{
		UTextBlock* W = T->ConstructWidget<UTextBlock>(UTextBlock::StaticClass(), Name);
		W->SetText(FText::FromString(Text));
		W->SetColorAndOpacity(FSlateColor(FLinearColor::White));
		FSlateFontInfo Font = W->GetFont();
		Font.Size = 18;
		W->SetFont(Font);
		W->SetJustification(ETextJustify::Center);
		W->SetVisibility(ESlateVisibility::HitTestInvisible);
		W->bIsVariable = true;
		return W;
	}

	/**
	 * WBP_<Core>Choice (Mod Manager story 4, core.ui.choice): SizeBox "Frame" (min width 160) -> Border "Background" ->
	 * HorizontalBox "HBox" -> [Button "Prev" -> TextBlock "PrevLabel" ("<"), TextBlock "Value" (fills, centred),
	 * Button "Next" -> TextBlock "NextLabel" (">")]. The arrows have no face, a faint light on hover. Lua holds the options
	 * and the index; the widget only shows them. Functions:
	 *   SetValueText(NewText: String)       Value.SetText(NewText)
	 *   SetArrows(PrevOn, NextOn: Bool, OnR, OnG, OnB, OnA, OffR, OffG, OffB, OffA: Float)
	 *                                       Prev/Next SetIsEnabled(PrevOn/NextOn), their labels in On or Off colour
	 *   SetValueLook(Font: Object, Size, R, G, B, A: Float)   Value, PrevLabel and NextLabel font (Font, Size); Value colour
	 *   SetBackground(R, G, B, A), SetBackgroundPadding(Padding)                as on the text widget
	 *   SetBackgroundMaterial(Material, R, G, B, A, Padding), SetBackgroundSolid() as on the text widget (the worn strip)
	 *   SetTag(NewTag: String)              CoreTag = NewTag
	 *   <Core>_OnPrev(), <Core>_OnNext()    PrevCount / NextCount += 1. Prev.OnClicked / Next.OnClicked call them and
	 *                                       nothing else; each dependent's Lua post-hooks them by full path (story 15's
	 *                                       click pattern)
	 *   SetFocusLook(Focused: Bool)         core story 27: Background's content tint (theme text -> hover colour) on or off
	 *   SetArrowTints(HR, HG, HB, HA, PR, PG, PB, PA: Float)   UI design system story 1: Prev's and Next's style with
	 *                                       the Hovered brush tinted H and the Pressed brush P, their background colour
	 *                                       white (each tint absolute; the generated 0.10 / 0.18 stay the defaults)
	 * UI design system story 2 (G4, G13; the defaults unchanged: glyphs, dimmed ends, no value padding, silent):
	 *   SetArrowTextures(Left, Right: Texture2D, SizeX, SizeY, R, G, B, AN, AH, AP, PadL, PadT, PadR, PadB, PressedPadT,
	 *                    PressedPadB: Float)   the game's arrows: Image brushes per state, padding, the labels Hidden in boxes of the arrow's size
	 *   SetArrowGlyphs()                    the generated arrow style and the < > labels back
	 *   SetEndMode(Collapse: Bool)          EndCollapse: SetArrows then Collapses an off arrow (else every arrow Visible)
	 *   SetValuePadding(L, T, R, B: Float)  Value's slot padding
	 *   SetSounds(Pressed, Hovered: SoundBase)   both arrows' pressed and hovered sounds (None: silent)
	 * Core story 27: the class default is focusable (the choice takes keyboard focus); its arrows are not.
	 */
	UWidgetBlueprint* BuildChoice(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sChoice"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		const FString PrevFn = Core + TEXT("_OnPrev"), NextFn = Core + TEXT("_OnNext");
		CheckNames({TEXT("SetValueText"), TEXT("SetArrows"), TEXT("SetValueLook"), TEXT("SetBackground"), TEXT("SetBackgroundPadding"),
			TEXT("SetBackgroundMaterial"), TEXT("SetBackgroundSolid"), TEXT("SetBackgroundBox"), TEXT("SetTag"), *PrevFn, *NextFn, TEXT("SetFocusLook"),
			TEXT("SetArrowTints"), TEXT("SetArrowTextures"), TEXT("SetArrowGlyphs"), TEXT("SetEndMode"), TEXT("SetValuePadding"), TEXT("SetSounds")});

		UWidgetTree* T = WBP->WidgetTree;
		USizeBox* Frame = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("Frame"));
		Frame->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Frame->SetMinDesiredWidth(160.f);
		Frame->bIsVariable = true;
		T->RootWidget = Frame;
		UBorder* Background = RootBackground(T);
		USizeBoxSlot* BgSlot = CastChecked<USizeBoxSlot>(Frame->AddChild(Background));
		BgSlot->SetHorizontalAlignment(HAlign_Fill);
		BgSlot->SetVerticalAlignment(VAlign_Fill);
		UHorizontalBox* HBox = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("HBox"));
		HBox->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		HBox->bIsVariable = true;
		UBorderSlot* BoxSlot = CastChecked<UBorderSlot>(Background->AddChild(HBox));
		BoxSlot->SetPadding(FMargin(0.f));
		BoxSlot->SetHorizontalAlignment(HAlign_Fill);
		BoxSlot->SetVerticalAlignment(VAlign_Center);
		auto Arrow = [&](const TCHAR* Name, const TCHAR* LabelName, const TCHAR* Glyph) -> UButton*
		{
			UButton* B = T->ConstructWidget<UButton>(UButton::StaticClass(), Name);
			B->SetStyle(ArrowStyle());
			PRAGMA_DISABLE_DEPRECATION_WARNINGS
			B->IsFocusable = false; // core story 27: the choice itself takes focus, never its arrows (read when its SButton is built)
			PRAGMA_ENABLE_DEPRECATION_WARNINGS
			B->bIsVariable = true;
			// UI design system story 2: the label sits in a SizeBox "<Name>Box" (no overrides by default, so it measures
			// as the label alone): SetArrowTextures gives it the game arrow's size and hides the label (Hidden, not
			// Collapsed: a Slate compound with a collapsed child measures zero, padding and all).
			USizeBox* Box = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), *(FString(Name) + TEXT("Box")));
			Box->SetVisibility(ESlateVisibility::HitTestInvisible);
			Box->bIsVariable = true;
			UButtonSlot* S = CastChecked<UButtonSlot>(B->AddChild(Box));
			S->SetPadding(FMargin(0.f));
			S->SetHorizontalAlignment(HAlign_Center);
			S->SetVerticalAlignment(VAlign_Center);
			USizeBoxSlot* LS = CastChecked<USizeBoxSlot>(Box->AddChild(PlainText(T, LabelName, Glyph)));
			LS->SetHorizontalAlignment(HAlign_Center);
			LS->SetVerticalAlignment(VAlign_Center);
			return B;
		};
		UButton* Prev = Arrow(TEXT("Prev"), TEXT("PrevLabel"), TEXT("<"));
		UTextBlock* Value = PlainText(T, TEXT("Value"), TEXT(""));
		UButton* Next = Arrow(TEXT("Next"), TEXT("NextLabel"), TEXT(">"));
		for (UWidget* W : {static_cast<UWidget*>(Prev), static_cast<UWidget*>(Value), static_cast<UWidget*>(Next)})
		{
			UHorizontalBoxSlot* S = CastChecked<UHorizontalBoxSlot>(HBox->AddChild(W));
			S->SetPadding(FMargin(0.f));
			S->SetVerticalAlignment(VAlign_Center);
			S->SetHorizontalAlignment(W == Value ? HAlign_Fill : HAlign_Center);
			if (W == Value) S->SetSize(FSlateChildSize(ESlateSizeRule::Fill));
		}
		for (const TCHAR* W : {TEXT("Frame"), TEXT("Background"), TEXT("HBox"), TEXT("Prev"), TEXT("PrevBox"), TEXT("PrevLabel"), TEXT("Value"), TEXT("Next"), TEXT("NextBox"), TEXT("NextLabel")})
		{
			WBP->OnVariableAdded(W);
		}
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("PrevCount"), IntT(), TEXT("0"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("NextCount"), IntT(), TEXT("0"));
		// UI design system story 2: an arrow at an end is Collapsed instead of dimmed (SetEndMode), off by default.
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("EndCollapse"), BoolT(), TEXT("false"));

		FFunc SetValueText = AddFunction(WBP, TEXT("SetValueText"), {{TEXT("NewText"), StrT()}}, {});
		FParams ArrowsIn = {{TEXT("PrevOn"), BoolT()}, {TEXT("NextOn"), BoolT()}};
		for (const TCHAR* State : {TEXT("On"), TEXT("Off")})
		{
			for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")}) ArrowsIn.Add({FName(FString(State) + Ch), RealT()});
		}
		FFunc SetArrows = AddFunction(WBP, TEXT("SetArrows"), ArrowsIn, {});
		FFunc SetLook = AddFunction(WBP, TEXT("SetValueLook"), {{TEXT("Font"), ObjT(UObject::StaticClass())}, {TEXT("Size"), RealT()},
			{TEXT("R"), RealT()}, {TEXT("G"), RealT()}, {TEXT("B"), RealT()}, {TEXT("A"), RealT()}}, {});
		FFunc SetBg = AddSetBackground(WBP);
		FFunc SetPad = AddFunction(WBP, TEXT("SetBackgroundPadding"), {{TEXT("Padding"), RealT()}}, {});
		FMaterialFns Mat = AddBackgroundMaterial(WBP);
		FFunc SetTag = AddTag(WBP);
		FFunc OnPrev = AddFunction(WBP, FName(PrevFn), {}, {});
		FFunc OnNext = AddFunction(WBP, FName(NextFn), {}, {});
		FFunc Focus = AddTintFocusLook(WBP);
		FParams ArrowTintsIn;
		for (const TCHAR* State : {TEXT("H"), TEXT("P")})
		{
			for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")}) ArrowTintsIn.Add({FName(FString(State) + Ch), RealT()});
		}
		FFunc SetArrowTints = AddFunction(WBP, TEXT("SetArrowTints"), ArrowTintsIn, {});
		// UI design system story 2 (G4, G13): the game's arrow textures or the glyphs back, the end mode, the value's
		// padding, the arrows' click sounds.
		FParams TexIn = {{TEXT("Left"), ObjT(UTexture2D::StaticClass())}, {TEXT("Right"), ObjT(UTexture2D::StaticClass())}};
		for (const TCHAR* N : {TEXT("SizeX"), TEXT("SizeY"), TEXT("R"), TEXT("G"), TEXT("B"), TEXT("AN"), TEXT("AH"), TEXT("AP"),
		                       TEXT("PadL"), TEXT("PadT"), TEXT("PadR"), TEXT("PadB"), TEXT("PressedPadT"), TEXT("PressedPadB")})
		{
			TexIn.Add({FName(N), RealT()});
		}
		FFunc SetArrowTextures = AddFunction(WBP, TEXT("SetArrowTextures"), TexIn, {});
		FFunc SetArrowGlyphs = AddFunction(WBP, TEXT("SetArrowGlyphs"), {}, {});
		FFunc SetEndMode = AddFunction(WBP, TEXT("SetEndMode"), {{TEXT("Collapse"), BoolT()}}, {});
		FFunc SetValuePadding = AddFunction(WBP, TEXT("SetValuePadding"), {{TEXT("L"), RealT()}, {TEXT("T"), RealT()}, {TEXT("R"), RealT()},
			{TEXT("B"), RealT()}}, {});
		FFunc SetSounds = AddSounds(WBP);
		if (!Compile(WBP)) return nullptr;
		FillTintFocusLook(WBP, Focus);
		FillBackground(WBP, SetBg, SetPad);
		FillBackgroundMaterial(WBP, Mat);
		FillTag(WBP, SetTag);
		FillButtonSounds(WBP, SetSounds, {TEXT("Prev"), TEXT("Next")});
		{
			// SetEndMode(Collapse): EndCollapse = Collapse (SetArrows reads it).
			FGraph G(WBP, SetEndMode.G);
			UK2Node_VariableSet* Set = G.Set(TEXT("EndCollapse"));
			G.Link(SetEndMode.Entry, TEXT("Collapse"), Set, TEXT("EndCollapse"));
			G.Chain({SetEndMode.Entry, Set});
		}
		{
			// SetValuePadding(L, T, R, B): Value's HorizontalBoxSlot padding.
			FGraph G(WBP, SetValuePadding.G);
			UK2Node_VariableGet* GetValue = G.Get(TEXT("Value"));
			UK2Node_CallFunction* AsSlot = G.Call(UWidgetLayoutLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidgetLayoutLibrary, SlotAsHorizontalBoxSlot));
			G.Link(GetValue, TEXT("Value"), AsSlot, TEXT("Widget"));
			UK2Node_CallFunction* SetP = G.Call(UHorizontalBoxSlot::StaticClass(), GET_FUNCTION_NAME_CHECKED(UHorizontalBoxSlot, SetPadding));
			G.Link(AsSlot, PN_Ret, SetP, PN_Self);
			G.Link(MarginOf(G, G.Pin(SetValuePadding.Entry, TEXT("L")), G.Pin(SetValuePadding.Entry, TEXT("T")), G.Pin(SetValuePadding.Entry, TEXT("R")),
				G.Pin(SetValuePadding.Entry, TEXT("B"))), G.Pin(SetP, TEXT("InPadding")));
			G.Chain({SetValuePadding.Entry, SetP});
		}
		{
			// SetArrowTextures(Left, Right, SizeX, SizeY, R, G, B, AN, AH, AP, PadL, PadT, PadR, PadB, PressedPadT,
			// PressedPadB): each arrow's style (its sounds kept) with Image brushes of its texture, SizeX x SizeY, in
			// (R, G, B) at AN normal, AH hovered, AP pressed, no brush disabled; padding L/T/R/B, pressed L/PressedPadT/
			// R/PressedPadB; its background colour white; its glyph label Hidden in a SizeBox of (SizeX - PadL - PadR) x
			// (SizeY - PadT - PadB), so the arrow measures SizeX x SizeY as the game's.
			// SetArrowGlyphs(): the generator's arrow style back (no face, (1, 1, 1, 0.10) hovered, 0.18 pressed,
			// padding 10/2; its sounds kept), background colour white, the labels HitTestInvisible, the SizeBoxes cleared.
			for (const bool bTex : {true, false})
			{
				const FFunc& Fn = bTex ? SetArrowTextures : SetArrowGlyphs;
				FGraph G(WBP, Fn.G);
				TArray<UEdGraphNode*> Seq = {Fn.Entry};
				const TPair<const TCHAR*, const TCHAR*> Arrows[] = {{TEXT("Prev"), TEXT("Left")}, {TEXT("Next"), TEXT("Right")}};
				for (const TPair<const TCHAR*, const TCHAR*>& A : Arrows)
				{
					TMap<FName, UEdGraphPin*> Set;
					if (bTex)
					{
						UEdGraphPin* Size = Vec2Of(G, G.Pin(Fn.Entry, TEXT("SizeX")), G.Pin(Fn.Entry, TEXT("SizeY")));
						auto Img = [&](const TCHAR* APin) -> UEdGraphPin*
						{
							UK2Node_CallFunction* C = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, MakeColor));
							for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B")}) G.Link(Fn.Entry, FName(Ch), C, FName(Ch));
							G.Link(Fn.Entry, FName(APin), C, TEXT("A"));
							return BrushOf(G, {{FName(TEXT("ResourceObject")), G.Pin(Fn.Entry, FName(A.Value))},
								{GET_MEMBER_NAME_CHECKED(FSlateBrush, ImageSize), Size},
								{GET_MEMBER_NAME_CHECKED(FSlateBrush, TintColor), SlateColorOf(G, G.Pin(C, PN_Ret))}},
								{{GET_MEMBER_NAME_CHECKED(FSlateBrush, DrawAs), TEXT("Image")}});
						};
						Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, Normal), Img(TEXT("AN")));
						Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, Hovered), Img(TEXT("AH")));
						Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, Pressed), Img(TEXT("AP")));
						Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, Disabled), BrushOf(G, {}, {{GET_MEMBER_NAME_CHECKED(FSlateBrush, DrawAs), TEXT("NoDrawType")}}));
						Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, NormalPadding), MarginOf(G, G.Pin(Fn.Entry, TEXT("PadL")), G.Pin(Fn.Entry, TEXT("PadT")),
							G.Pin(Fn.Entry, TEXT("PadR")), G.Pin(Fn.Entry, TEXT("PadB"))));
						Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, PressedPadding), MarginOf(G, G.Pin(Fn.Entry, TEXT("PadL")), G.Pin(Fn.Entry, TEXT("PressedPadT")),
							G.Pin(Fn.Entry, TEXT("PadR")), G.Pin(Fn.Entry, TEXT("PressedPadB"))));
					}
					else
					{
						// ArrowStyle(): solid brushes (no resource) in these tints, padding (10, 2)
						auto Solid = [&](float Alpha) -> UEdGraphPin*
						{
							return BrushOf(G, {{GET_MEMBER_NAME_CHECKED(FSlateBrush, TintColor), SlateColorOf(G, G.Pin(ConstColor(G, 1.f, 1.f, 1.f, Alpha), PN_Ret))}}, {});
						};
						UEdGraphPin* None = Solid(0.f);
						Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, Normal), None);
						Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, Disabled), None);
						Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, Hovered), Solid(0.10f));
						Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, Pressed), Solid(0.18f));
						UK2Node_MakeStruct* M = G.MakeStruct(FMargin::StaticStruct());
						G.Default(M, GET_MEMBER_NAME_CHECKED(FMargin, Left), TEXT("10.0"));
						G.Default(M, GET_MEMBER_NAME_CHECKED(FMargin, Right), TEXT("10.0"));
						G.Default(M, GET_MEMBER_NAME_CHECKED(FMargin, Top), TEXT("2.0"));
						G.Default(M, GET_MEMBER_NAME_CHECKED(FMargin, Bottom), TEXT("2.0"));
						Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, NormalPadding), G.OnlyOutput(M));
						Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, PressedPadding), G.OnlyOutput(M));
					}
					Seq.Add(RestyleButton(G, FName(A.Key), Set));
					UK2Node_VariableGet* GetBtn = G.Get(FName(A.Key));
					UK2Node_CallFunction* White = ConstColor(G, 1.f, 1.f, 1.f, 1.f);
					UK2Node_CallFunction* Tint = G.Call(UButton::StaticClass(), GET_FUNCTION_NAME_CHECKED(UButton, SetBackgroundColor));
					G.Link(GetBtn, FName(A.Key), Tint, PN_Self);
					G.Link(White, PN_Ret, Tint, TEXT("InBackgroundColor"));
					Seq.Add(Tint);
					const FName LabelVar = FName(FString(A.Key) + TEXT("Label"));
					UK2Node_VariableGet* GetLabel = G.Get(LabelVar);
					UK2Node_CallFunction* Vis = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, SetVisibility));
					G.Link(GetLabel, LabelVar, Vis, PN_Self);
					G.Default(Vis, TEXT("InVisibility"), bTex ? TEXT("Hidden") : TEXT("HitTestInvisible"));
					Seq.Add(Vis);
					// the label's SizeBox: textures, the game arrow's size less the padding (the button then measures
					// SizeX x SizeY, as the game's arrow, whose button has no content); glyphs, no overrides
					const FName BoxVar = FName(FString(A.Key) + TEXT("Box"));
					UK2Node_VariableGet* GetBox = G.Get(BoxVar);
					if (bTex)
					{
						auto Less = [&](const TCHAR* Size, const TCHAR* P1, const TCHAR* P2) -> UEdGraphPin*
						{
							UK2Node_CallFunction* S1 = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Subtract_DoubleDouble));
							G.Link(Fn.Entry, FName(Size), S1, TEXT("A"));
							G.Link(Fn.Entry, FName(P1), S1, TEXT("B"));
							UK2Node_CallFunction* S2 = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Subtract_DoubleDouble));
							G.Link(S1, PN_Ret, S2, TEXT("A"));
							G.Link(Fn.Entry, FName(P2), S2, TEXT("B"));
							return G.Pin(S2, PN_Ret);
						};
						UK2Node_CallFunction* W = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, SetWidthOverride));
						G.Link(GetBox, BoxVar, W, PN_Self);
						G.Link(Less(TEXT("SizeX"), TEXT("PadL"), TEXT("PadR")), G.Pin(W, TEXT("InWidthOverride")));
						UK2Node_CallFunction* H = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, SetHeightOverride));
						G.Link(GetBox, BoxVar, H, PN_Self);
						G.Link(Less(TEXT("SizeY"), TEXT("PadT"), TEXT("PadB")), G.Pin(H, TEXT("InHeightOverride")));
						Seq.Add(W);
						Seq.Add(H);
					}
					else
					{
						UK2Node_CallFunction* W = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, ClearWidthOverride));
						G.Link(GetBox, BoxVar, W, PN_Self);
						UK2Node_CallFunction* H = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, ClearHeightOverride));
						G.Link(GetBox, BoxVar, H, PN_Self);
						Seq.Add(W);
						Seq.Add(H);
					}
				}
				for (int32 I = 1; I < Seq.Num(); ++I) G.Link(Seq[I - 1], PN_Then, Seq[I], PN_Exec);
			}
		}
		{
			// UI design system story 1: SetArrowTints(H, P): each arrow's Hovered and Pressed brushes re-tinted.
			FGraph G(WBP, SetArrowTints.G);
			UK2Node_CallFunction* H = ColorFrom(G, SetArrowTints.Entry, TEXT("H"));
			UK2Node_CallFunction* P = ColorFrom(G, SetArrowTints.Entry, TEXT("P"));
			TPair<UK2Node_CallFunction*, UK2Node_CallFunction*> A = RetintButton(G, TEXT("Prev"), {
				{GET_MEMBER_NAME_CHECKED(FButtonStyle, Hovered), G.Pin(H, PN_Ret)},
				{GET_MEMBER_NAME_CHECKED(FButtonStyle, Pressed), G.Pin(P, PN_Ret)}});
			TPair<UK2Node_CallFunction*, UK2Node_CallFunction*> B = RetintButton(G, TEXT("Next"), {
				{GET_MEMBER_NAME_CHECKED(FButtonStyle, Hovered), G.Pin(H, PN_Ret)},
				{GET_MEMBER_NAME_CHECKED(FButtonStyle, Pressed), G.Pin(P, PN_Ret)}});
			G.Chain({SetArrowTints.Entry, A.Key, A.Value, B.Key, B.Value});
		}
		FillCounter(WBP, OnPrev, TEXT("PrevCount"));
		FillCounter(WBP, OnNext, TEXT("NextCount"));
		{
			FGraph G(WBP, SetValueText.G);
			UK2Node_VariableGet* GetValue = G.Get(TEXT("Value"));
			UK2Node_CallFunction* ToText = G.Call(UKismetTextLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetTextLibrary, Conv_StringToText));
			G.Link(SetValueText.Entry, TEXT("NewText"), ToText, TEXT("InString"));
			UK2Node_CallFunction* Set = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetText));
			G.Link(GetValue, TEXT("Value"), Set, PN_Self);
			G.Link(ToText, PN_Ret, Set, TEXT("InText"));
			G.Chain({SetValueText.Entry, Set});
		}
		{
			// SetArrows: each arrow enabled or not, its label in the On or the Off colour.
			// UI design system story 2: then each arrow Visible, or Collapsed when it is off and EndCollapse is set (the
			// game's picker collapses the arrow at an end; EndCollapse is false by default, so the arrows stay Visible).
			FGraph G(WBP, SetArrows.G);
			UK2Node_CallFunction* On = ColorFrom(G, SetArrows.Entry, TEXT("On"));
			UK2Node_CallFunction* Off = ColorFrom(G, SetArrows.Entry, TEXT("Off"));
			const TPair<const TCHAR*, const TCHAR*> Arrows[] = {{TEXT("Prev"), TEXT("PrevOn")}, {TEXT("Next"), TEXT("NextOn")}};
			TArray<UEdGraphPin*> Tails = {G.Pin(SetArrows.Entry, PN_Then)};
			for (const TPair<const TCHAR*, const TCHAR*>& A : Arrows)
			{
				UK2Node_VariableGet* GetBtn = G.Get(A.Key);
				UK2Node_CallFunction* En = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, SetIsEnabled));
				G.Link(GetBtn, A.Key, En, PN_Self);
				G.Link(SetArrows.Entry, A.Value, En, TEXT("bInIsEnabled"));
				UK2Node_CallFunction* Pick = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, SelectColor));
				G.Link(On, PN_Ret, Pick, TEXT("A"));
				G.Link(Off, PN_Ret, Pick, TEXT("B"));
				G.Link(SetArrows.Entry, A.Value, Pick, TEXT("bPickA"));
				const FName LabelVar = FName(FString(A.Key) + TEXT("Label"));
				UK2Node_VariableGet* GetLabel = G.Get(LabelVar);
				UK2Node_CallFunction* SetC = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetColorAndOpacity));
				G.Link(GetLabel, LabelVar, SetC, PN_Self);
				G.Link(SlateColorOf(G, G.Pin(Pick, PN_Ret)), G.Pin(SetC, TEXT("InColorAndOpacity")));
				// Show = On or not EndCollapse
				UK2Node_VariableGet* GetEnd = G.Get(TEXT("EndCollapse"));
				UK2Node_CallFunction* NotEnd = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Not_PreBool));
				G.Link(GetEnd, TEXT("EndCollapse"), NotEnd, TEXT("A"));
				UK2Node_CallFunction* Show = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, BooleanOR));
				G.Link(SetArrows.Entry, A.Value, Show, TEXT("A"));
				G.Link(NotEnd, PN_Ret, Show, TEXT("B"));
				UK2Node_IfThenElse* Br = G.Branch();
				G.Link(Show, PN_Ret, Br, UEdGraphSchema_K2::PN_Condition);
				UK2Node_CallFunction* VisOn = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, SetVisibility));
				G.Link(GetBtn, A.Key, VisOn, PN_Self);
				G.Default(VisOn, TEXT("InVisibility"), TEXT("Visible"));
				UK2Node_CallFunction* VisOff = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, SetVisibility));
				G.Link(GetBtn, A.Key, VisOff, PN_Self);
				G.Default(VisOff, TEXT("InVisibility"), TEXT("Collapsed"));
				for (UEdGraphPin* T0 : Tails) G.Link(T0, G.Pin(En, PN_Exec));
				G.Link(En, PN_Then, SetC, PN_Exec);
				G.Link(SetC, PN_Then, Br, PN_Exec);
				G.Link(Br, UEdGraphSchema_K2::PN_Then, VisOn, PN_Exec);
				G.Link(Br, UEdGraphSchema_K2::PN_Else, VisOff, PN_Exec);
				Tails = {G.Pin(VisOn, PN_Then), G.Pin(VisOff, PN_Then)};
			}
		}
		{
			// SetValueLook: the three texts' font, the value's colour.
			FGraph G(WBP, SetLook.G);
			UEdGraphPin* Info = FontInfoOf(G, G.Pin(SetLook.Entry, TEXT("Font")), G.Pin(SetLook.Entry, TEXT("Size")));
			TArray<UEdGraphNode*> Seq = {SetLook.Entry};
			for (const TCHAR* Var : {TEXT("Value"), TEXT("PrevLabel"), TEXT("NextLabel")})
			{
				UK2Node_VariableGet* GetT = G.Get(Var);
				UK2Node_CallFunction* SetF = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetFont));
				G.Link(GetT, Var, SetF, PN_Self);
				G.Link(Info, G.Pin(SetF, TEXT("InFontInfo")));
				Seq.Add(SetF);
			}
			UK2Node_CallFunction* Make = ColorFrom(G, SetLook.Entry, TEXT(""));
			UK2Node_VariableGet* GetValue = G.Get(TEXT("Value"));
			UK2Node_CallFunction* SetC = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetColorAndOpacity));
			G.Link(GetValue, TEXT("Value"), SetC, PN_Self);
			G.Link(SlateColorOf(G, G.Pin(Make, PN_Ret)), G.Pin(SetC, TEXT("InColorAndOpacity")));
			Seq.Add(SetC);
			for (int32 I = 1; I < Seq.Num(); ++I) G.Link(Seq[I - 1], PN_Then, Seq[I], PN_Exec);
		}
		{
			// Event graph: Prev.OnClicked -> <Core>_OnPrev(), Next.OnClicked -> <Core>_OnNext(), nothing else.
			UEdGraph* EG = FBlueprintEditorUtils::FindEventGraph(WBP);
			ClearGraph(WBP, EG);
			FGraph G(WBP, EG);
			UK2Node_ComponentBoundEvent* P = BindEvent(WBP, EG, G, TEXT("Prev"), UButton::StaticClass(), TEXT("OnClicked"));
			G.Chain({P, G.CallSelf(FName(PrevFn))});
			UK2Node_ComponentBoundEvent* N = BindEvent(WBP, EG, G, TEXT("Next"), UButton::StaticClass(), TEXT("OnClicked"));
			G.Chain({N, G.CallSelf(FName(NextFn))});
		}
		if (!Compile(WBP)) return nullptr;
		// Core story 27: the widget itself takes keyboard focus (the window's Lua focus model moves it here).
		UUserWidget* CDO = CastChecked<UUserWidget>(WBP->GeneratedClass->GetDefaultObject());
		CDO->SetIsFocusable(true);
		CDO->MarkPackageDirty();
		UE_LOG(LogCoreGen, Display, TEXT("CHOICE %s class default focusable=%s"), *WBP->GetPathName(), CDO->IsFocusable() ? TEXT("true") : TEXT("false"));
		if (!Save(WBP)) return nullptr;
		return WBP;
	}

	/**
	 * WBP_<Core>Slider (Mod Manager story 4, core.ui.slider): SizeBox "Frame" (min width 280) -> HorizontalBox "HBox" ->
	 * [Slider "Bar" (fills; MouseUsesStep, not focusable; the game's Settings slider style as generated defaults: bar 2 px
	 * (0.44, 0.51, 0.52, 0.8), hover (0.7, 0.79, 0.79, 1); handle 8x20 (0.86, 0.92, 0.89, 1), hover (1, 1, 0.97, 1)),
	 * SizeBox "BoxSize" (112 wide, 8 units left of it: room for a short hint) -> Border "Background" -> EditableText "Box" (centred, selects all
	 * on focus, Escape reverts)]. The sync lives here, never in Lua: Bar.OnValueChanged writes the box on every drag
	 * frame (Conv_DoubleToText with at most Decimals fraction digits, no grouping). Lua hears only the end of a drag and
	 * the box's commit. Functions:
	 *   SetRange(Min, Max, Step: Float, NewDecimals: Int)   Bar min, max and step size; Decimals = NewDecimals
	 *   SetSliderValue(Value: Float)        Bar.SetValue(Value), the box shows it (as a drag frame would)
	 *   SetSliderEmpty(Value: Float)        Bar.SetValue(Value), the box empty (its hint shows): the Default state
	 *   SetHint(Hint: String)               Box's hint text
	 *   SetBoxWidth(W: Float)               BoxSize width override (Lua widens the box while it shows a hint)
	 *   SetEnabledState(Enabled: Bool)      Bar and Box SetIsEnabled
	 *   SetBoxLook(Font: Object, Size: Float)   Box's font (the colour is the game's text colour, generated)
	 *   CopySliderStyle(Template: Slider)   Bar.WidgetStyle = Template.WidgetStyle (the game's Settings slider, read live)
	 *   SetBackground(R, G, B, A), SetBackgroundPadding(Padding)                the box's Border, as on the text widget
	 *   SetBackgroundMaterial(Material, R, G, B, A, Padding), SetBackgroundSolid() as on the text widget (the worn strip)
	 *   SetTag(NewTag: String)              CoreTag = NewTag
	 *   <Core>_OnSliderEnd()                EndCount += 1; Bar.OnMouseCaptureEnd and OnControllerCaptureEnd call it
	 *   <Core>_OnSliderCommit()             CommitCount += 1; Box.OnTextCommitted (Enter or focus lost) calls it
	 *   SetFocusLook(Focused: Bool)         core story 27: the number box's content tint (text -> hover colour) on or off
	 * Core story 27: the class default is focusable (the slider takes keyboard focus; the Bar is not, the Box only by
	 * mouse, for typing).
	 */
	UWidgetBlueprint* BuildSlider(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sSlider"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		const FString EndFn = Core + TEXT("_OnSliderEnd"), CommitFn = Core + TEXT("_OnSliderCommit");
		CheckNames({TEXT("SetRange"), TEXT("SetSliderValue"), TEXT("SetSliderEmpty"), TEXT("SetHint"), TEXT("SetBoxWidth"), TEXT("SetEnabledState"), TEXT("SetBoxLook"),
			TEXT("CopySliderStyle"), TEXT("SetBackground"), TEXT("SetBackgroundPadding"), TEXT("SetBackgroundMaterial"), TEXT("SetBackgroundSolid"), TEXT("SetBackgroundBox"),
			TEXT("SetTag"), *EndFn, *CommitFn, TEXT("SetFocusLook")});

		UWidgetTree* T = WBP->WidgetTree;
		USizeBox* Frame = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("Frame"));
		Frame->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Frame->SetMinDesiredWidth(280.f);
		Frame->bIsVariable = true;
		T->RootWidget = Frame;
		UHorizontalBox* HBox = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("HBox"));
		HBox->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		HBox->bIsVariable = true;
		USizeBoxSlot* HSlot = CastChecked<USizeBoxSlot>(Frame->AddChild(HBox));
		HSlot->SetHorizontalAlignment(HAlign_Fill);
		HSlot->SetVerticalAlignment(VAlign_Center);
		USlider* Bar = T->ConstructWidget<USlider>(USlider::StaticClass(), TEXT("Bar"));
		{
			FSliderStyle St = Bar->GetWidgetStyle();
			const FSlateBrush BarN = SolidBrush(FLinearColor(0.44f, 0.51f, 0.52f, 0.8f));
			const FSlateBrush ThumbN = SolidBrush(FLinearColor(0.86f, 0.92f, 0.89f, 1.f), FVector2D(8.f, 20.f));
			St.SetNormalBarImage(BarN).SetDisabledBarImage(BarN).SetHoveredBarImage(SolidBrush(FLinearColor(0.7f, 0.79f, 0.79f, 1.f)));
			St.SetNormalThumbImage(ThumbN).SetDisabledThumbImage(ThumbN).SetHoveredThumbImage(SolidBrush(FLinearColor(1.f, 1.f, 0.97f, 1.f), FVector2D(8.f, 20.f)));
			St.SetBarThickness(2.f);
			Bar->SetWidgetStyle(St);
		}
		Bar->SetSliderBarColor(FLinearColor::White);
		Bar->SetSliderHandleColor(FLinearColor::White);
		Bar->MouseUsesStep = true;
		Bar->IsFocusable = false;
		Bar->SetMinValue(0.f);
		Bar->SetMaxValue(1.f);
		Bar->SetStepSize(0.01f);
		Bar->SetVisibility(ESlateVisibility::Visible);
		Bar->bIsVariable = true;
		USizeBox* BoxSize = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("BoxSize"));
		BoxSize->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		BoxSize->SetWidthOverride(112.f);
		BoxSize->bIsVariable = true;
		UBorder* Background = RootBackground(T);
		USizeBoxSlot* BgSlot = CastChecked<USizeBoxSlot>(BoxSize->AddChild(Background));
		BgSlot->SetHorizontalAlignment(HAlign_Fill);
		BgSlot->SetVerticalAlignment(VAlign_Fill);
		UEditableText* Box = T->ConstructWidget<UEditableText>(UEditableText::StaticClass(), TEXT("Box"));
		{
			FEditableTextStyle St = Box->WidgetStyle;
			St.SetColorAndOpacity(FSlateColor(FLinearColor(0.82f, 0.85f, 0.84f, 1.f))); // theme.game.text
			FSlateFontInfo Font = St.Font;
			Font.Size = 18;
			St.SetFont(Font);
			Box->SetWidgetStyle(St);
		}
		Box->SetJustification(ETextJustify::Center);
		Box->SetSelectAllTextWhenFocused(true);
		Box->SetRevertTextOnEscape(true);
		Box->SetClearKeyboardFocusOnCommit(true);
		Box->SetVisibility(ESlateVisibility::Visible);
		Box->bIsVariable = true;
		UBorderSlot* TextSlot = CastChecked<UBorderSlot>(Background->AddChild(Box));
		TextSlot->SetPadding(FMargin(4.f, 2.f));
		TextSlot->SetHorizontalAlignment(HAlign_Fill);
		TextSlot->SetVerticalAlignment(VAlign_Center);
		{
			UHorizontalBoxSlot* S = CastChecked<UHorizontalBoxSlot>(HBox->AddChild(Bar));
			S->SetSize(FSlateChildSize(ESlateSizeRule::Fill));
			S->SetVerticalAlignment(VAlign_Center);
			S->SetPadding(FMargin(0.f));
			UHorizontalBoxSlot* B = CastChecked<UHorizontalBoxSlot>(HBox->AddChild(BoxSize));
			B->SetVerticalAlignment(VAlign_Center);
			B->SetPadding(FMargin(8.f, 0.f, 0.f, 0.f));
		}
		for (const TCHAR* W : {TEXT("Frame"), TEXT("HBox"), TEXT("Bar"), TEXT("BoxSize"), TEXT("Background"), TEXT("Box")}) WBP->OnVariableAdded(W);
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("Decimals"), IntT(), TEXT("0"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("EndCount"), IntT(), TEXT("0"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("CommitCount"), IntT(), TEXT("0"));

		FFunc SetRange = AddFunction(WBP, TEXT("SetRange"), {{TEXT("Min"), RealT()}, {TEXT("Max"), RealT()}, {TEXT("Step"), RealT()}, {TEXT("NewDecimals"), IntT()}}, {});
		FFunc SetValue = AddFunction(WBP, TEXT("SetSliderValue"), {{TEXT("Value"), RealT()}}, {});
		FFunc SetEmpty = AddFunction(WBP, TEXT("SetSliderEmpty"), {{TEXT("Value"), RealT()}}, {});
		FFunc SetHint = AddFunction(WBP, TEXT("SetHint"), {{TEXT("Hint"), StrT()}}, {});
		FFunc SetBoxWidth = AddFunction(WBP, TEXT("SetBoxWidth"), {{TEXT("W"), RealT()}}, {});
		FFunc SetEnabled = AddFunction(WBP, TEXT("SetEnabledState"), {{TEXT("Enabled"), BoolT()}}, {});
		FFunc SetLook = AddFunction(WBP, TEXT("SetBoxLook"), {{TEXT("Font"), ObjT(UObject::StaticClass())}, {TEXT("Size"), RealT()}}, {});
		FFunc CopyStyle = AddFunction(WBP, TEXT("CopySliderStyle"), {{TEXT("Template"), ObjT(USlider::StaticClass())}}, {});
		FFunc SetBg = AddSetBackground(WBP);
		FFunc SetPad = AddFunction(WBP, TEXT("SetBackgroundPadding"), {{TEXT("Padding"), RealT()}}, {});
		FMaterialFns Mat = AddBackgroundMaterial(WBP);
		FFunc SetTag = AddTag(WBP);
		FFunc OnEnd = AddFunction(WBP, FName(EndFn), {}, {});
		FFunc OnCommit = AddFunction(WBP, FName(CommitFn), {}, {});
		FFunc Focus = AddTintFocusLook(WBP);
		if (!Compile(WBP)) return nullptr;
		FillTintFocusLook(WBP, Focus);
		FillBackground(WBP, SetBg, SetPad);
		FillBackgroundMaterial(WBP, Mat);
		FillTag(WBP, SetTag);
		FillCounter(WBP, OnEnd, TEXT("EndCount"));
		FillCounter(WBP, OnCommit, TEXT("CommitCount"));
		/** Box.SetText(Conv_DoubleToText(Value pin, at most Decimals fraction digits, no grouping)); returns the SetText node. */
		auto BoxShows = [](FGraph& G, UEdGraphPin* ValuePin) -> UK2Node_CallFunction*
		{
			UK2Node_CallFunction* ToText = G.Call(UKismetTextLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetTextLibrary, Conv_DoubleToText));
			G.Link(ValuePin, G.Pin(ToText, TEXT("Value")));
			G.Default(ToText, TEXT("RoundingMode"), TEXT("HalfFromZero"));
			G.Default(ToText, TEXT("bUseGrouping"), TEXT("false"));
			G.Default(ToText, TEXT("MinimumFractionalDigits"), TEXT("0"));
			UK2Node_VariableGet* GetDec = G.Get(TEXT("Decimals"));
			G.Link(GetDec, TEXT("Decimals"), ToText, TEXT("MaximumFractionalDigits"));
			UK2Node_VariableGet* GetBox = G.Get(TEXT("Box"));
			UK2Node_CallFunction* Set = G.Call(UEditableText::StaticClass(), GET_FUNCTION_NAME_CHECKED(UEditableText, SetText));
			G.Link(GetBox, TEXT("Box"), Set, PN_Self);
			G.Link(ToText, PN_Ret, Set, TEXT("InText"));
			return Set;
		};
		{
			FGraph G(WBP, SetRange.G);
			UK2Node_VariableGet* GetBar = G.Get(TEXT("Bar"));
			TArray<UEdGraphNode*> Seq = {SetRange.Entry};
			const TPair<FName, const TCHAR*> Calls[] = {{GET_FUNCTION_NAME_CHECKED(USlider, SetMinValue), TEXT("Min")},
				{GET_FUNCTION_NAME_CHECKED(USlider, SetMaxValue), TEXT("Max")}, {GET_FUNCTION_NAME_CHECKED(USlider, SetStepSize), TEXT("Step")}};
			for (const TPair<FName, const TCHAR*>& C : Calls)
			{
				UK2Node_CallFunction* N = G.Call(USlider::StaticClass(), C.Key);
				G.Link(GetBar, TEXT("Bar"), N, PN_Self);
				G.Link(SetRange.Entry, C.Value, N, TEXT("InValue"));
				Seq.Add(N);
			}
			UK2Node_VariableSet* SetDec = G.Set(TEXT("Decimals"));
			G.Link(SetRange.Entry, TEXT("NewDecimals"), SetDec, TEXT("Decimals"));
			Seq.Add(SetDec);
			for (int32 I = 1; I < Seq.Num(); ++I) G.Link(Seq[I - 1], PN_Then, Seq[I], PN_Exec);
		}
		for (const FFunc* F : {&SetValue, &SetEmpty})
		{
			FGraph G(WBP, F->G);
			UK2Node_VariableGet* GetBar = G.Get(TEXT("Bar"));
			UK2Node_CallFunction* SetV = G.Call(USlider::StaticClass(), GET_FUNCTION_NAME_CHECKED(USlider, SetValue));
			G.Link(GetBar, TEXT("Bar"), SetV, PN_Self);
			G.Link(F->Entry, TEXT("Value"), SetV, TEXT("InValue"));
			UK2Node_CallFunction* SetT;
			if (F == &SetValue)
			{
				SetT = BoxShows(G, G.Pin(F->Entry, TEXT("Value")));
			}
			else
			{
				UK2Node_VariableGet* GetBox = G.Get(TEXT("Box"));
				SetT = G.Call(UEditableText::StaticClass(), GET_FUNCTION_NAME_CHECKED(UEditableText, SetText));
				G.Link(GetBox, TEXT("Box"), SetT, PN_Self); // InText left at its default: empty
			}
			G.Chain({F->Entry, SetV, SetT});
		}
		{
			FGraph G(WBP, SetHint.G);
			UK2Node_VariableGet* GetBox = G.Get(TEXT("Box"));
			UK2Node_CallFunction* ToText = G.Call(UKismetTextLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetTextLibrary, Conv_StringToText));
			G.Link(SetHint.Entry, TEXT("Hint"), ToText, TEXT("InString"));
			UK2Node_CallFunction* Set = G.Call(UEditableText::StaticClass(), GET_FUNCTION_NAME_CHECKED(UEditableText, SetHintText));
			G.Link(GetBox, TEXT("Box"), Set, PN_Self);
			G.Link(ToText, PN_Ret, Set, TEXT("InHintText"));
			G.Chain({SetHint.Entry, Set});
		}
		{
			FGraph G(WBP, SetBoxWidth.G);
			UK2Node_VariableGet* GetSize = G.Get(TEXT("BoxSize"));
			UK2Node_CallFunction* SetW = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, SetWidthOverride));
			G.Link(GetSize, TEXT("BoxSize"), SetW, PN_Self);
			G.Link(SetBoxWidth.Entry, TEXT("W"), SetW, TEXT("InWidthOverride"));
			G.Chain({SetBoxWidth.Entry, SetW});
		}
		{
			FGraph G(WBP, SetEnabled.G);
			TArray<UEdGraphNode*> Seq = {SetEnabled.Entry};
			for (const TCHAR* Var : {TEXT("Bar"), TEXT("Box")})
			{
				UK2Node_VariableGet* GetW = G.Get(Var);
				UK2Node_CallFunction* Set = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, SetIsEnabled));
				G.Link(GetW, Var, Set, PN_Self);
				G.Link(SetEnabled.Entry, TEXT("Enabled"), Set, TEXT("bInIsEnabled"));
				Seq.Add(Set);
			}
			for (int32 I = 1; I < Seq.Num(); ++I) G.Link(Seq[I - 1], PN_Then, Seq[I], PN_Exec);
		}
		{
			FGraph G(WBP, SetLook.G);
			UK2Node_VariableGet* GetBox = G.Get(TEXT("Box"));
			UEdGraphPin* Info = FontInfoOf(G, G.Pin(SetLook.Entry, TEXT("Font")), G.Pin(SetLook.Entry, TEXT("Size")));
			UK2Node_CallFunction* SetF = G.Call(UEditableText::StaticClass(), GET_FUNCTION_NAME_CHECKED(UEditableText, SetFont));
			G.Link(GetBox, TEXT("Box"), SetF, PN_Self);
			G.Link(Info, G.Pin(SetF, TEXT("InFontInfo")));
			G.Chain({SetLook.Entry, SetF});
		}
		{
			// CopySliderStyle(Template): Bar.WidgetStyle = Template.WidgetStyle. Slate's slider draws from the property
			// (it holds a pointer to it), so the next value change repaints it in the new style.
			FGraph G(WBP, CopyStyle.G);
			FGraphNodeCreator<UK2Node_VariableGet> GC(*G.G);
			UK2Node_VariableGet* GetStyle = GC.CreateNode(false);
			GetStyle->VariableReference.SetExternalMember(TEXT("WidgetStyle"), USlider::StaticClass());
			G.Place(GetStyle);
			GC.Finalize();
			G.Link(CopyStyle.Entry, TEXT("Template"), GetStyle, PN_Self);
			FGraphNodeCreator<UK2Node_VariableSet> SC(*G.G);
			UK2Node_VariableSet* SetStyle = SC.CreateNode(false);
			SetStyle->VariableReference.SetExternalMember(TEXT("WidgetStyle"), USlider::StaticClass());
			G.Place(SetStyle);
			SC.Finalize();
			UK2Node_VariableGet* GetBar = G.Get(TEXT("Bar"));
			G.Link(GetBar, TEXT("Bar"), SetStyle, PN_Self);
			G.Link(GetStyle, TEXT("WidgetStyle"), SetStyle, TEXT("WidgetStyle"));
			G.Chain({CopyStyle.Entry, SetStyle});
		}
		{
			// Event graph: the drag writes the box (no Lua), its end and the box's commit call the hookable functions.
			UEdGraph* EG = FBlueprintEditorUtils::FindEventGraph(WBP);
			ClearGraph(WBP, EG);
			FGraph G(WBP, EG);
			UK2Node_ComponentBoundEvent* Changed = BindEvent(WBP, EG, G, TEXT("Bar"), USlider::StaticClass(), TEXT("OnValueChanged"));
			G.Chain({Changed, BoxShows(G, G.Pin(Changed, TEXT("Value")))});
			for (const TCHAR* D : {TEXT("OnMouseCaptureEnd"), TEXT("OnControllerCaptureEnd")})
			{
				UK2Node_ComponentBoundEvent* E = BindEvent(WBP, EG, G, TEXT("Bar"), USlider::StaticClass(), D);
				G.Chain({E, G.CallSelf(FName(EndFn))});
			}
			UK2Node_ComponentBoundEvent* Commit = BindEvent(WBP, EG, G, TEXT("Box"), UEditableText::StaticClass(), TEXT("OnTextCommitted"));
			G.Chain({Commit, G.CallSelf(FName(CommitFn))});
		}
		if (!Compile(WBP)) return nullptr;
		// Core story 27: the widget itself takes keyboard focus (the window's Lua focus model moves it here).
		UUserWidget* CDO = CastChecked<UUserWidget>(WBP->GeneratedClass->GetDefaultObject());
		CDO->SetIsFocusable(true);
		CDO->MarkPackageDirty();
		UE_LOG(LogCoreGen, Display, TEXT("SLIDER %s class default focusable=%s"), *WBP->GetPathName(), CDO->IsFocusable() ? TEXT("true") : TEXT("false"));
		if (!Save(WBP)) return nullptr;
		return WBP;
	}

	/**
	 * WBP_<Core>Textbox (Mod Manager v2 story 4, core.ui.textbox, core 0.25.0): SizeBox "Frame" (width override 320) ->
	 * Border "Background" -> EditableText "Box" (single line, the slider's number box look: theme.game.text, size 18,
	 * left-aligned). Box: RevertTextOnEscape false, ClearKeyboardFocusOnCommit true, SelectAllTextWhenFocused false.
	 * Lua holds the text; the widget only shows it and reports. Functions:
	 *   SetBoxText(NewText: String)          Box.SetText(NewText)
	 *   SetHint(Hint: String)                Box.SetHintText(Hint)
	 *   SetWidth(W: Float)                   Frame.SetWidthOverride(W)
	 *   SetEnabledState(Enabled: Bool)       Box.SetIsEnabled(Enabled)
	 *   SetBoxLook(Font: Object, Size: Float) Box.SetFont(FontInfo(Font, Size))
	 *   SetBackground(R, G, B, A), SetBackgroundPadding(Padding)                as on the text widget
	 *   SetBackgroundMaterial(Material, R, G, B, A, Padding), SetBackgroundSolid() as on the text widget (the worn strip)
	 *   SetTag(NewTag: String)               CoreTag = NewTag
	 *   <Core>_OnTextboxChanged(), <Core>_OnTextboxCommit()   ChangeCount / CommitCount += 1. Box.OnTextChanged and
	 *                                        Box.OnTextCommitted call them and nothing else; each dependent's Lua
	 *                                        post-hooks them by full path and reads Box itself
	 *   SetFocusLook(Focused: Bool)          Background's content tint (theme text -> hover colour) on or off
	 *   SetUnderline(R, G, B, A, Height: Float)   UI design system story 3: Image "Underline" (Frame -> Overlay "Layers" ->
	 *                                        [Background, Underline], bottom, full width; Collapsed by default): its colour
	 *                                        and height, shown while A > 0 (a Polar Night text box's focus look)
	 * UI design system story 8 (CAP-1; the defaults unchanged). The first two read and write only their parameters, so
	 * core's Lua calls them on the class default object for the game's own text boxes too:
	 *   StyleBoxText(Target: EditableText, TR, TG, TB, TA, CR, CG, CB, CA, SR, SG, SB, SA: Float)   Target's style with
	 *                                        its text colour T, its caret brush tinted C and its selection brush tinted S,
	 *                                        written through the WidgetStyle property (its C++ setter reaches Slate; the
	 *                                        engine draws the hint in the text colour at 0.35)
	 *   CopyBoxStyle(From, To: EditableText) To.WidgetStyle = From.WidgetStyle (a restore from an archetype)
	 *   SetFrame(FR, FG, FB, FA, OR, OG, OB, OA, Width: Float)   Background's brush a flat RoundedBox (radius 0) of fill F
	 *                                        and outline O at Width, its brush colour white (nucleus's frame)
	 * The class default is focusable (the field takes keyboard focus; Accept on it gives Box the keyboard focus).
	 */
	UWidgetBlueprint* BuildTextbox(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sTextbox"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		const FString ChangedFn = Core + TEXT("_OnTextboxChanged"), CommitFn = Core + TEXT("_OnTextboxCommit");
		CheckNames({TEXT("SetBoxText"), TEXT("SetHint"), TEXT("SetWidth"), TEXT("SetEnabledState"), TEXT("SetBoxLook"),
			TEXT("SetBackground"), TEXT("SetBackgroundPadding"), TEXT("SetBackgroundMaterial"), TEXT("SetBackgroundSolid"), TEXT("SetBackgroundBox"),
			TEXT("SetTag"), *ChangedFn, *CommitFn, TEXT("SetFocusLook"), TEXT("SetUnderline"),
			TEXT("StyleBoxText"), TEXT("CopyBoxStyle"), TEXT("SetFrame")});

		UWidgetTree* T = WBP->WidgetTree;
		USizeBox* Frame = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("Frame"));
		Frame->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Frame->SetWidthOverride(320.f);
		Frame->bIsVariable = true;
		T->RootWidget = Frame;
		// UI design system story 3: an Overlay "Layers" between Frame and Background, so the focus underline can sit at the
		// box's bottom edge (its slots give Background what Frame's slot gave it: Fill across, centred).
		UOverlay* Layers = T->ConstructWidget<UOverlay>(UOverlay::StaticClass(), TEXT("Layers"));
		Layers->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Layers->bIsVariable = true;
		USizeBoxSlot* LayersSlot = CastChecked<USizeBoxSlot>(Frame->AddChild(Layers));
		LayersSlot->SetHorizontalAlignment(HAlign_Fill);
		LayersSlot->SetVerticalAlignment(VAlign_Center);
		UBorder* Background = RootBackground(T);
		UOverlaySlot* BgSlot = CastChecked<UOverlaySlot>(Layers->AddChild(Background));
		BgSlot->SetHorizontalAlignment(HAlign_Fill);
		BgSlot->SetVerticalAlignment(VAlign_Center);
		UImage* Underline = T->ConstructWidget<UImage>(UImage::StaticClass(), TEXT("Underline"));
		Underline->SetVisibility(ESlateVisibility::Collapsed);
		{
			FSlateBrush LineBrush;
			LineBrush.ImageSize = FVector2D(8.f, 2.f);
			Underline->SetBrush(LineBrush);
		}
		Underline->bIsVariable = true;
		{
			UOverlaySlot* S = CastChecked<UOverlaySlot>(Layers->AddChild(Underline));
			S->SetHorizontalAlignment(HAlign_Fill);
			S->SetVerticalAlignment(VAlign_Bottom);
		}
		UEditableText* Box = T->ConstructWidget<UEditableText>(UEditableText::StaticClass(), TEXT("Box"));
		{
			FEditableTextStyle St = Box->WidgetStyle;
			St.SetColorAndOpacity(FSlateColor(FLinearColor(0.82f, 0.85f, 0.84f, 1.f))); // theme.game.text
			FSlateFontInfo Font = St.Font;
			Font.Size = 18;
			St.SetFont(Font);
			Box->SetWidgetStyle(St);
		}
		Box->SetJustification(ETextJustify::Left);
		Box->SetSelectAllTextWhenFocused(false);
		Box->SetRevertTextOnEscape(false);
		Box->SetClearKeyboardFocusOnCommit(true);
		Box->SetVisibility(ESlateVisibility::Visible);
		Box->bIsVariable = true;
		UBorderSlot* TextSlot = CastChecked<UBorderSlot>(Background->AddChild(Box));
		TextSlot->SetPadding(FMargin(8.f, 4.f));
		TextSlot->SetHorizontalAlignment(HAlign_Fill);
		TextSlot->SetVerticalAlignment(VAlign_Center);
		for (const TCHAR* W : {TEXT("Frame"), TEXT("Layers"), TEXT("Background"), TEXT("Underline"), TEXT("Box")}) WBP->OnVariableAdded(W);
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("ChangeCount"), IntT(), TEXT("0"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("CommitCount"), IntT(), TEXT("0"));

		FFunc SetText = AddFunction(WBP, TEXT("SetBoxText"), {{TEXT("NewText"), StrT()}}, {});
		FFunc SetHint = AddFunction(WBP, TEXT("SetHint"), {{TEXT("Hint"), StrT()}}, {});
		FFunc SetWidth = AddFunction(WBP, TEXT("SetWidth"), {{TEXT("W"), RealT()}}, {});
		FFunc SetEnabled = AddFunction(WBP, TEXT("SetEnabledState"), {{TEXT("Enabled"), BoolT()}}, {});
		FFunc SetLook = AddFunction(WBP, TEXT("SetBoxLook"), {{TEXT("Font"), ObjT(UObject::StaticClass())}, {TEXT("Size"), RealT()}}, {});
		FFunc SetBg = AddSetBackground(WBP);
		FFunc SetPad = AddFunction(WBP, TEXT("SetBackgroundPadding"), {{TEXT("Padding"), RealT()}}, {});
		FMaterialFns Mat = AddBackgroundMaterial(WBP);
		FFunc SetTag = AddTag(WBP);
		FFunc OnChanged = AddFunction(WBP, FName(ChangedFn), {}, {});
		FFunc OnCommit = AddFunction(WBP, FName(CommitFn), {}, {});
		FFunc Focus = AddTintFocusLook(WBP);
		FFunc SetUnderline = AddFunction(WBP, TEXT("SetUnderline"), {{TEXT("R"), RealT()}, {TEXT("G"), RealT()}, {TEXT("B"), RealT()},
			{TEXT("A"), RealT()}, {TEXT("Height"), RealT()}}, {}); // UI design system story 3
		// UI design system story 8: the text's, caret's and selection's colours, the archetype copy, the flat frame.
		FParams BoxTextIn = {{TEXT("Target"), ObjT(UEditableText::StaticClass())}};
		for (const TCHAR* P : {TEXT("T"), TEXT("C"), TEXT("S")})
		{
			for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")}) BoxTextIn.Add({FName(FString(P) + Ch), RealT()});
		}
		FFunc BoxText = AddFunction(WBP, TEXT("StyleBoxText"), BoxTextIn, {});
		FFunc CopyBox = AddFunction(WBP, TEXT("CopyBoxStyle"), {{TEXT("From"), ObjT(UEditableText::StaticClass())},
			{TEXT("To"), ObjT(UEditableText::StaticClass())}}, {});
		FParams FrameIn;
		for (const TCHAR* P : {TEXT("F"), TEXT("O")})
		{
			for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")}) FrameIn.Add({FName(FString(P) + Ch), RealT()});
		}
		FrameIn.Add({TEXT("Width"), RealT()});
		FFunc SetFrame = AddFunction(WBP, TEXT("SetFrame"), FrameIn, {});
		if (!Compile(WBP)) return nullptr;
		{
			// StyleBoxText(Target, T, C, S): Target.WidgetStyle = its style with ColorAndOpacity T, CaretImage tinted C and
			// BackgroundImageSelected tinted S (the property's C++ setter, SetWidgetStyle, hands it to Slate).
			FGraph G(WBP, BoxText.G);
			UEdGraphPin* Target = G.Pin(BoxText.Entry, TEXT("Target"));
			FGraphNodeCreator<UK2Node_VariableGet> GC(*G.G);
			UK2Node_VariableGet* GetStyle = GC.CreateNode(false);
			GetStyle->VariableReference.SetExternalMember(TEXT("WidgetStyle"), UEditableText::StaticClass());
			G.Place(GetStyle);
			GC.Finalize();
			G.Link(Target, G.Pin(GetStyle, PN_Self));
			UK2Node_BreakStruct* Br = BreakOf(G, FEditableTextStyle::StaticStruct(), G.Pin(GetStyle, TEXT("WidgetStyle")));
			UEdGraphPin* Style = MakeFromBreak(G, FEditableTextStyle::StaticStruct(), Br, {
				{GET_MEMBER_NAME_CHECKED(FEditableTextStyle, ColorAndOpacity), SlateColorOf(G, ColorPin(G, BoxText.Entry, TEXT("T")))},
				{GET_MEMBER_NAME_CHECKED(FEditableTextStyle, CaretImage), BrushTinted(G, Br->FindPinChecked(GET_MEMBER_NAME_CHECKED(FEditableTextStyle, CaretImage), EGPD_Output),
					ColorPin(G, BoxText.Entry, TEXT("C")))},
				{GET_MEMBER_NAME_CHECKED(FEditableTextStyle, BackgroundImageSelected), BrushTinted(G,
					Br->FindPinChecked(GET_MEMBER_NAME_CHECKED(FEditableTextStyle, BackgroundImageSelected), EGPD_Output), ColorPin(G, BoxText.Entry, TEXT("S")))}});
			FGraphNodeCreator<UK2Node_VariableSet> SC(*G.G);
			UK2Node_VariableSet* SetStyle = SC.CreateNode(false);
			SetStyle->VariableReference.SetExternalMember(TEXT("WidgetStyle"), UEditableText::StaticClass());
			G.Place(SetStyle);
			SC.Finalize();
			G.Link(Target, G.Pin(SetStyle, PN_Self));
			G.Link(Style, G.Pin(SetStyle, TEXT("WidgetStyle")));
			G.Chain({BoxText.Entry, SetStyle});
		}
		{
			// CopyBoxStyle(From, To): To.WidgetStyle = From.WidgetStyle.
			FGraph G(WBP, CopyBox.G);
			FGraphNodeCreator<UK2Node_VariableGet> GC(*G.G);
			UK2Node_VariableGet* GetStyle = GC.CreateNode(false);
			GetStyle->VariableReference.SetExternalMember(TEXT("WidgetStyle"), UEditableText::StaticClass());
			G.Place(GetStyle);
			GC.Finalize();
			G.Link(G.Pin(CopyBox.Entry, TEXT("From")), G.Pin(GetStyle, PN_Self));
			FGraphNodeCreator<UK2Node_VariableSet> SC(*G.G);
			UK2Node_VariableSet* SetStyle = SC.CreateNode(false);
			SetStyle->VariableReference.SetExternalMember(TEXT("WidgetStyle"), UEditableText::StaticClass());
			G.Place(SetStyle);
			SC.Finalize();
			G.Link(G.Pin(CopyBox.Entry, TEXT("To")), G.Pin(SetStyle, PN_Self));
			G.Link(G.Pin(GetStyle, TEXT("WidgetStyle")), G.Pin(SetStyle, TEXT("WidgetStyle")));
			G.Chain({CopyBox.Entry, SetStyle});
		}
		{
			// SetFrame(F, O, Width): Background.SetBrush(a flat RoundedBox of fill F, outline O at Width), its brush colour white.
			FGraph G(WBP, SetFrame.G);
			UK2Node_VariableGet* GetBg = G.Get(TEXT("Background"));
			UEdGraphPin* Brush = FlatBrushOf(G, ColorPin(G, SetFrame.Entry, TEXT("F")), ColorPin(G, SetFrame.Entry, TEXT("O")),
				G.Pin(SetFrame.Entry, TEXT("Width")), nullptr);
			UK2Node_CallFunction* SetBrush = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetBrush));
			G.Link(GetBg, TEXT("Background"), SetBrush, PN_Self);
			G.Link(Brush, G.Pin(SetBrush, TEXT("InBrush")));
			UK2Node_CallFunction* SetColor = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetBrushColor));
			G.Link(GetBg, TEXT("Background"), SetColor, PN_Self);
			G.Link(ConstColor(G, 1.f, 1.f, 1.f, 1.f), PN_Ret, SetColor, TEXT("InBrushColor"));
			G.Chain({SetFrame.Entry, SetBrush, SetColor});
		}
		FillTintFocusLook(WBP, Focus);
		FillBackground(WBP, SetBg, SetPad);
		FillBackgroundMaterial(WBP, Mat);
		FillTag(WBP, SetTag);
		FillCounter(WBP, OnChanged, TEXT("ChangeCount"));
		FillCounter(WBP, OnCommit, TEXT("CommitCount"));
		{
			// SetUnderline(R, G, B, A, Height): Underline's colour and desired size (8 x Height), then HitTestInvisible when
			// A > 0, else Collapsed (the focus underline of a nucleus text box; nightmare never shows it).
			FGraph G(WBP, SetUnderline.G);
			UK2Node_VariableGet* GetLine = G.Get(TEXT("Underline"));
			UK2Node_CallFunction* SetC = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetColorAndOpacity));
			G.Link(GetLine, TEXT("Underline"), SetC, PN_Self);
			G.Link(ColorFrom(G, SetUnderline.Entry, TEXT("")), PN_Ret, SetC, TEXT("InColorAndOpacity"));
			UK2Node_CallFunction* Eight = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Conv_IntToDouble));
			G.Default(Eight, TEXT("InInt"), TEXT("8"));
			UK2Node_CallFunction* SetS = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetDesiredSizeOverride));
			G.Link(GetLine, TEXT("Underline"), SetS, PN_Self);
			G.Link(Vec2Of(G, G.Pin(Eight, PN_Ret), G.Pin(SetUnderline.Entry, TEXT("Height"))), G.Pin(SetS, TEXT("DesiredSize")));
			UK2Node_CallFunction* Pos = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Greater_DoubleDouble));
			G.Link(SetUnderline.Entry, TEXT("A"), Pos, TEXT("A"));
			G.Default(Pos, TEXT("B"), TEXT("0.0"));
			UK2Node_IfThenElse* Br = G.Branch();
			G.Link(Pos, PN_Ret, Br, UEdGraphSchema_K2::PN_Condition);
			UK2Node_CallFunction* Show = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, SetVisibility));
			G.Link(GetLine, TEXT("Underline"), Show, PN_Self);
			G.Default(Show, TEXT("InVisibility"), TEXT("HitTestInvisible"));
			UK2Node_CallFunction* Hide = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, SetVisibility));
			G.Link(GetLine, TEXT("Underline"), Hide, PN_Self);
			G.Default(Hide, TEXT("InVisibility"), TEXT("Collapsed"));
			G.Chain({SetUnderline.Entry, SetC, SetS, Br});
			G.Link(Br, UEdGraphSchema_K2::PN_Then, Show, PN_Exec);
			G.Link(Br, UEdGraphSchema_K2::PN_Else, Hide, PN_Exec);
		}
		{
			// SetBoxText(NewText): Box.SetText(Conv_StringToText(NewText)).
			FGraph G(WBP, SetText.G);
			UK2Node_VariableGet* GetBox = G.Get(TEXT("Box"));
			UK2Node_CallFunction* ToText = G.Call(UKismetTextLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetTextLibrary, Conv_StringToText));
			G.Link(SetText.Entry, TEXT("NewText"), ToText, TEXT("InString"));
			UK2Node_CallFunction* Set = G.Call(UEditableText::StaticClass(), GET_FUNCTION_NAME_CHECKED(UEditableText, SetText));
			G.Link(GetBox, TEXT("Box"), Set, PN_Self);
			G.Link(ToText, PN_Ret, Set, TEXT("InText"));
			G.Chain({SetText.Entry, Set});
		}
		{
			// SetHint(Hint): Box.SetHintText(Conv_StringToText(Hint)).
			FGraph G(WBP, SetHint.G);
			UK2Node_VariableGet* GetBox = G.Get(TEXT("Box"));
			UK2Node_CallFunction* ToText = G.Call(UKismetTextLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetTextLibrary, Conv_StringToText));
			G.Link(SetHint.Entry, TEXT("Hint"), ToText, TEXT("InString"));
			UK2Node_CallFunction* Set = G.Call(UEditableText::StaticClass(), GET_FUNCTION_NAME_CHECKED(UEditableText, SetHintText));
			G.Link(GetBox, TEXT("Box"), Set, PN_Self);
			G.Link(ToText, PN_Ret, Set, TEXT("InHintText"));
			G.Chain({SetHint.Entry, Set});
		}
		{
			FGraph G(WBP, SetWidth.G);
			UK2Node_VariableGet* GetFrame = G.Get(TEXT("Frame"));
			UK2Node_CallFunction* SetW = G.Call(USizeBox::StaticClass(), GET_FUNCTION_NAME_CHECKED(USizeBox, SetWidthOverride));
			G.Link(GetFrame, TEXT("Frame"), SetW, PN_Self);
			G.Link(SetWidth.Entry, TEXT("W"), SetW, TEXT("InWidthOverride"));
			G.Chain({SetWidth.Entry, SetW});
		}
		{
			FGraph G(WBP, SetEnabled.G);
			UK2Node_VariableGet* GetBox = G.Get(TEXT("Box"));
			UK2Node_CallFunction* Set = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, SetIsEnabled));
			G.Link(GetBox, TEXT("Box"), Set, PN_Self);
			G.Link(SetEnabled.Entry, TEXT("Enabled"), Set, TEXT("bInIsEnabled"));
			G.Chain({SetEnabled.Entry, Set});
		}
		{
			FGraph G(WBP, SetLook.G);
			UK2Node_VariableGet* GetBox = G.Get(TEXT("Box"));
			UEdGraphPin* Info = FontInfoOf(G, G.Pin(SetLook.Entry, TEXT("Font")), G.Pin(SetLook.Entry, TEXT("Size")));
			UK2Node_CallFunction* SetF = G.Call(UEditableText::StaticClass(), GET_FUNCTION_NAME_CHECKED(UEditableText, SetFont));
			G.Link(GetBox, TEXT("Box"), SetF, PN_Self);
			G.Link(Info, G.Pin(SetF, TEXT("InFontInfo")));
			G.Chain({SetLook.Entry, SetF});
		}
		{
			// Event graph: the box's change and commit call the hookable counters (Lua reads Box itself).
			UEdGraph* EG = FBlueprintEditorUtils::FindEventGraph(WBP);
			ClearGraph(WBP, EG);
			FGraph G(WBP, EG);
			UK2Node_ComponentBoundEvent* Changed = BindEvent(WBP, EG, G, TEXT("Box"), UEditableText::StaticClass(), TEXT("OnTextChanged"));
			G.Chain({Changed, G.CallSelf(FName(ChangedFn))});
			UK2Node_ComponentBoundEvent* Commit = BindEvent(WBP, EG, G, TEXT("Box"), UEditableText::StaticClass(), TEXT("OnTextCommitted"));
			G.Chain({Commit, G.CallSelf(FName(CommitFn))});
		}
		if (!Compile(WBP)) return nullptr;
		// The widget itself takes keyboard focus (the window's Lua focus model moves it here; Accept hands it to Box).
		UUserWidget* CDO = CastChecked<UUserWidget>(WBP->GeneratedClass->GetDefaultObject());
		CDO->SetIsFocusable(true);
		CDO->MarkPackageDirty();
		UE_LOG(LogCoreGen, Display, TEXT("TEXTBOX %s class default focusable=%s"), *WBP->GetPathName(), CDO->IsFocusable() ? TEXT("true") : TEXT("false"));
		if (!Save(WBP)) return nullptr;
		return WBP;
	}

	/**
	 * Core story 55: WBP_<Core>Tab, one tab of a tab bar (tabs.lua builds a bar's tabs into its panel widget's HBox):
	 * SizeBox "Box" (self-hit-test-invisible) -> Button "Btn" (no face in any state, padding 0) -> Overlay "Layers"
	 * (hit-test invisible) -> [Border "Plate" (the selected tab's plate: Lua sets its colour, alpha 0 draws none; padding
	 * 16, 6) -> HorizontalBox "Content" -> [TextBlock "Label", TextBlock "Badge" (6 units before it; Lua collapses an
	 * empty one)], Image "Underline" (at the bottom, the tab's width, 2 units high; its colour alpha 0 draws none)].
	 * Functions:
	 *   SetTag(NewTag: String)                 CoreTag = NewTag
	 *   SetTabText(NewLabel, NewBadge: String) the Label's and the Badge's texts
	 *   SetTabFont(Font: Object, Size: Float)  the Label's and the Badge's font
	 *   SetTabLook(PR, PG, PB, PA, UR, UG, UB, UA, TR, TG, TB, TA, BR, BG, BB, BA: Float)
	 *                                          plate colour P, underline colour U, label colour T, badge colour B
	 *   SetTabEnabled(Enabled: Bool)           Btn.SetIsEnabled (a disabled tab takes no click and no hover)
	 *   <Core>_OnTabClicked()                  ClickCount += 1; Btn.OnClicked calls it
	 *   <Core>_OnTabHover()                    HoverCount += 1; Btn.OnHovered sets Hovered = true, OnUnhovered false, and
	 *                                          both then call it (Lua reads Hovered and draws the look)
	 *   SetSounds(Pressed, Hovered: SoundBase)   UI design system story 2 (G13): Btn's click sounds (None: silent)
	 * Each dependent's Lua post-hooks both counters by full path. Btn takes keyboard focus (the class default doesn't).
	 */
	UWidgetBlueprint* BuildTab(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sTab"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		const FString ClickFn = Core + TEXT("_OnTabClicked"), HoverFn = Core + TEXT("_OnTabHover");
		CheckNames({TEXT("SetTag"), TEXT("SetTabText"), TEXT("SetTabFont"), TEXT("SetTabLook"), TEXT("SetTabEnabled"), *ClickFn, *HoverFn, TEXT("SetSounds")});

		UWidgetTree* T = WBP->WidgetTree;
		USizeBox* Box = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("Box"));
		Box->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Box->bIsVariable = true;
		T->RootWidget = Box;
		UButton* Btn = T->ConstructWidget<UButton>(UButton::StaticClass(), TEXT("Btn"));
		{
			FButtonStyle St;
			const FLinearColor None(1.f, 1.f, 1.f, 0.f);
			St.SetNormal(SolidBrush(None));
			St.SetHovered(SolidBrush(None));
			St.SetPressed(SolidBrush(None));
			St.SetDisabled(SolidBrush(None));
			St.SetNormalPadding(FMargin(0.f));
			St.SetPressedPadding(FMargin(0.f));
			Btn->SetStyle(St);
		}
		Btn->bIsVariable = true;
		USizeBoxSlot* BtnSlot = CastChecked<USizeBoxSlot>(Box->AddChild(Btn));
		BtnSlot->SetHorizontalAlignment(HAlign_Fill);
		BtnSlot->SetVerticalAlignment(VAlign_Fill);
		UOverlay* Layers = T->ConstructWidget<UOverlay>(UOverlay::StaticClass(), TEXT("Layers"));
		Layers->SetVisibility(ESlateVisibility::HitTestInvisible);
		UButtonSlot* LayersSlot = CastChecked<UButtonSlot>(Btn->AddChild(Layers));
		LayersSlot->SetPadding(FMargin(0.f));
		LayersSlot->SetHorizontalAlignment(HAlign_Fill);
		LayersSlot->SetVerticalAlignment(VAlign_Fill);
		UBorder* Plate = T->ConstructWidget<UBorder>(UBorder::StaticClass(), TEXT("Plate"));
		Plate->SetBrushColor(FLinearColor(0.f, 0.f, 0.f, 0.f));
		Plate->SetPadding(FMargin(16.f, 6.f));
		Plate->SetVisibility(ESlateVisibility::HitTestInvisible);
		Plate->bIsVariable = true;
		UOverlaySlot* PlateSlot = CastChecked<UOverlaySlot>(Layers->AddChild(Plate));
		PlateSlot->SetHorizontalAlignment(HAlign_Fill);
		PlateSlot->SetVerticalAlignment(VAlign_Fill);
		UHorizontalBox* Content = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("Content"));
		Content->SetVisibility(ESlateVisibility::HitTestInvisible);
		UBorderSlot* ContentSlot = CastChecked<UBorderSlot>(Plate->AddChild(Content));
		ContentSlot->SetPadding(FMargin(0.f));
		ContentSlot->SetHorizontalAlignment(HAlign_Center);
		ContentSlot->SetVerticalAlignment(VAlign_Center);
		UTextBlock* Label = PlainText(T, TEXT("Label"), TEXT(""));
		UTextBlock* Badge = PlainText(T, TEXT("Badge"), TEXT(""));
		Label->bIsVariable = true;
		Badge->bIsVariable = true;
		for (UTextBlock* Tb : {Label, Badge})
		{
			UHorizontalBoxSlot* S = CastChecked<UHorizontalBoxSlot>(Content->AddChild(Tb));
			S->SetPadding(FMargin(Tb == Badge ? 6.f : 0.f, 0.f, 0.f, 0.f));
			S->SetHorizontalAlignment(HAlign_Center);
			S->SetVerticalAlignment(VAlign_Center);
		}
		UImage* Underline = T->ConstructWidget<UImage>(UImage::StaticClass(), TEXT("Underline"));
		Underline->SetBrush(SolidBrush(FLinearColor::White, FVector2D(8.f, 2.f)));
		Underline->SetColorAndOpacity(FLinearColor(1.f, 1.f, 1.f, 0.f));
		Underline->SetVisibility(ESlateVisibility::HitTestInvisible);
		Underline->bIsVariable = true;
		UOverlaySlot* LineSlot = CastChecked<UOverlaySlot>(Layers->AddChild(Underline));
		LineSlot->SetHorizontalAlignment(HAlign_Fill);
		LineSlot->SetVerticalAlignment(VAlign_Bottom);
		for (const TCHAR* W : {TEXT("Box"), TEXT("Btn"), TEXT("Layers"), TEXT("Plate"), TEXT("Content"), TEXT("Label"), TEXT("Badge"), TEXT("Underline")}) WBP->OnVariableAdded(W);
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("ClickCount"), IntT(), TEXT("0"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("HoverCount"), IntT(), TEXT("0"));
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("Hovered"), BoolT(), TEXT("false"));

		FFunc SetTag = AddTag(WBP);
		FFunc SetText = AddFunction(WBP, TEXT("SetTabText"), {{TEXT("NewLabel"), StrT()}, {TEXT("NewBadge"), StrT()}}, {});
		FFunc SetFont = AddFunction(WBP, TEXT("SetTabFont"), {{TEXT("Font"), ObjT(UObject::StaticClass())}, {TEXT("Size"), RealT()}}, {});
		FParams LookIn;
		for (const TCHAR* Part : {TEXT("P"), TEXT("U"), TEXT("T"), TEXT("B")})
		{
			for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")})
			{
				LookIn.Add({FName(FString(Part) + Ch), RealT()});
			}
		}
		FFunc SetLook = AddFunction(WBP, TEXT("SetTabLook"), LookIn, {});
		FFunc SetEnabled = AddFunction(WBP, TEXT("SetTabEnabled"), {{TEXT("Enabled"), BoolT()}}, {});
		FFunc OnClicked = AddFunction(WBP, FName(ClickFn), {}, {});
		FFunc OnHover = AddFunction(WBP, FName(HoverFn), {}, {});
		FFunc SetSounds = AddSounds(WBP); // UI design system story 2 (G13): Btn's click sounds
		if (!Compile(WBP)) return nullptr;
		FillTag(WBP, SetTag);
		FillCounter(WBP, OnClicked, TEXT("ClickCount"));
		FillCounter(WBP, OnHover, TEXT("HoverCount"));
		FillButtonSounds(WBP, SetSounds, {TEXT("Btn")});
		{
			// SetTabText(Label, Badge): each TextBlock's SetText(Conv_StringToText(...)).
			FGraph G(WBP, SetText.G);
			UK2Node_VariableGet* GetLabel = G.Get(TEXT("Label"));
			UK2Node_CallFunction* ToL = G.Call(UKismetTextLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetTextLibrary, Conv_StringToText));
			G.Link(SetText.Entry, TEXT("NewLabel"), ToL, TEXT("InString"));
			UK2Node_CallFunction* SetL = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetText));
			G.Link(GetLabel, TEXT("Label"), SetL, PN_Self);
			G.Link(ToL, PN_Ret, SetL, TEXT("InText"));
			UK2Node_VariableGet* GetBadge = G.Get(TEXT("Badge"));
			UK2Node_CallFunction* ToB = G.Call(UKismetTextLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetTextLibrary, Conv_StringToText));
			G.Link(SetText.Entry, TEXT("NewBadge"), ToB, TEXT("InString"));
			UK2Node_CallFunction* SetB = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetText));
			G.Link(GetBadge, TEXT("Badge"), SetB, PN_Self);
			G.Link(ToB, PN_Ret, SetB, TEXT("InText"));
			G.Chain({SetText.Entry, SetL, SetB});
		}
		{
			// SetTabFont(Font, Size): both TextBlocks' SetFont(FontInfo(Font, Size)).
			FGraph G(WBP, SetFont.G);
			UEdGraphPin* Info = FontInfoOf(G, G.Pin(SetFont.Entry, TEXT("Font")), G.Pin(SetFont.Entry, TEXT("Size")));
			UK2Node_VariableGet* GetLabel = G.Get(TEXT("Label"));
			UK2Node_CallFunction* SetL = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetFont));
			G.Link(GetLabel, TEXT("Label"), SetL, PN_Self);
			G.Link(Info, G.Pin(SetL, TEXT("InFontInfo")));
			UK2Node_VariableGet* GetBadge = G.Get(TEXT("Badge"));
			UK2Node_CallFunction* SetB = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetFont));
			G.Link(GetBadge, TEXT("Badge"), SetB, PN_Self);
			G.Link(Info, G.Pin(SetB, TEXT("InFontInfo")));
			G.Chain({SetFont.Entry, SetL, SetB});
		}
		{
			// SetTabLook: Plate.SetBrushColor(P), Underline.SetColorAndOpacity(U), Label / Badge colours T / B.
			FGraph G(WBP, SetLook.G);
			UK2Node_VariableGet* GetPlate = G.Get(TEXT("Plate"));
			UK2Node_CallFunction* MakeP = ColorFrom(G, SetLook.Entry, TEXT("P"));
			UK2Node_CallFunction* SetP = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetBrushColor));
			G.Link(GetPlate, TEXT("Plate"), SetP, PN_Self);
			G.Link(MakeP, PN_Ret, SetP, TEXT("InBrushColor"));
			UK2Node_VariableGet* GetLine = G.Get(TEXT("Underline"));
			UK2Node_CallFunction* MakeU = ColorFrom(G, SetLook.Entry, TEXT("U"));
			UK2Node_CallFunction* SetU = G.Call(UImage::StaticClass(), GET_FUNCTION_NAME_CHECKED(UImage, SetColorAndOpacity));
			G.Link(GetLine, TEXT("Underline"), SetU, PN_Self);
			G.Link(MakeU, PN_Ret, SetU, TEXT("InColorAndOpacity"));
			UK2Node_VariableGet* GetLabel = G.Get(TEXT("Label"));
			UK2Node_CallFunction* MakeT = ColorFrom(G, SetLook.Entry, TEXT("T"));
			UK2Node_CallFunction* SetT = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetColorAndOpacity));
			G.Link(GetLabel, TEXT("Label"), SetT, PN_Self);
			G.Link(SlateColorOf(G, G.Pin(MakeT, PN_Ret)), G.Pin(SetT, TEXT("InColorAndOpacity")));
			UK2Node_VariableGet* GetBadge = G.Get(TEXT("Badge"));
			UK2Node_CallFunction* MakeB = ColorFrom(G, SetLook.Entry, TEXT("B"));
			UK2Node_CallFunction* SetB = G.Call(UTextBlock::StaticClass(), GET_FUNCTION_NAME_CHECKED(UTextBlock, SetColorAndOpacity));
			G.Link(GetBadge, TEXT("Badge"), SetB, PN_Self);
			G.Link(SlateColorOf(G, G.Pin(MakeB, PN_Ret)), G.Pin(SetB, TEXT("InColorAndOpacity")));
			G.Chain({SetLook.Entry, SetP, SetU, SetT, SetB});
		}
		{
			FGraph G(WBP, SetEnabled.G);
			UK2Node_VariableGet* GetBtn = G.Get(TEXT("Btn"));
			UK2Node_CallFunction* Set = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, SetIsEnabled));
			G.Link(GetBtn, TEXT("Btn"), Set, PN_Self);
			G.Link(SetEnabled.Entry, TEXT("Enabled"), Set, TEXT("bInIsEnabled"));
			G.Chain({SetEnabled.Entry, Set});
		}
		{
			// Event graph: Btn.OnClicked -> <Core>_OnTabClicked(); OnHovered / OnUnhovered -> Hovered, <Core>_OnTabHover().
			UEdGraph* EG = FBlueprintEditorUtils::FindEventGraph(WBP);
			ClearGraph(WBP, EG);
			FGraph G(WBP, EG);
			UK2Node_ComponentBoundEvent* Clicked = BindEvent(WBP, EG, G, TEXT("Btn"), UButton::StaticClass(), TEXT("OnClicked"));
			G.Chain({Clicked, G.CallSelf(FName(ClickFn))});
			const TPair<const TCHAR*, const TCHAR*> Hovers[] = {{TEXT("OnHovered"), TEXT("true")}, {TEXT("OnUnhovered"), TEXT("false")}};
			for (const TPair<const TCHAR*, const TCHAR*>& E : Hovers)
			{
				UK2Node_ComponentBoundEvent* Ev = BindEvent(WBP, EG, G, TEXT("Btn"), UButton::StaticClass(), E.Key);
				UK2Node_VariableSet* SetH = G.Set(TEXT("Hovered"));
				G.Default(SetH, TEXT("Hovered"), E.Value);
				G.Chain({Ev, SetH, G.CallSelf(FName(HoverFn))});
			}
		}
		if (!Compile(WBP)) return nullptr;
		bool bAll = true;
		for (const FString& Fn : {ClickFn, HoverFn, FString(TEXT("SetTabLook")), FString(TEXT("SetTabText")), FString(TEXT("SetTabFont")), FString(TEXT("SetTabEnabled"))})
		{
			bAll &= WBP->GeneratedClass->FindFunctionByName(FName(Fn), EIncludeSuperFlag::ExcludeSuper) != nullptr;
		}
		UE_LOG(LogCoreGen, Display, TEXT("TAB %s functions=%s"), *WBP->GetPathName(), bAll ? TEXT("true") : TEXT("false"));
		if (!bAll) { UE_LOG(LogCoreGen, Error, TEXT("TAB: a function or counter did not compile into the class")); return nullptr; }
		if (!Save(WBP)) return nullptr;
		return WBP;
	}

	/**
	 * Core story 59 (core 0.37.0): WBP_<Core>Notice, the notice bar: SizeBox "Frame" (40 high, at least 320 wide; Lua
	 * sets both again and a fixed width) -> Border "Background" (transparent; Lua draws the level's colour) ->
	 * HorizontalBox "Box" -> [Image "Icon" (24 x 24, hidden until Lua gives it a texture), TextBlock "Text" (fills; one
	 * line, cut with an ellipsis), HorizontalBox "Action" (collapsed; core's action button goes in it)]. Everything but
	 * the action button is hit-test invisible. Functions:
	 *   SetTag(NewTag: String)             CoreTag = NewTag
	 * Lua draws the rest through the UMG widgets' own functions (notice.lua).
	 */
	UWidgetBlueprint* BuildNotice(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sNotice"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		CheckNames({TEXT("SetTag")});
		UWidgetTree* T = WBP->WidgetTree;
		USizeBox* Frame = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("Frame"));
		Frame->SetHeightOverride(40.f); // theme.notice.height
		Frame->SetMinDesiredWidth(320.f); // theme.notice.minWidth
		Frame->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Frame->bIsVariable = true;
		T->RootWidget = Frame;
		UBorder* Background = RootBackground(T);
		Background->SetPadding(FMargin(12.f, 0.f));
		USizeBoxSlot* BgSlot = CastChecked<USizeBoxSlot>(Frame->AddChild(Background));
		BgSlot->SetHorizontalAlignment(HAlign_Fill);
		BgSlot->SetVerticalAlignment(VAlign_Fill);
		UHorizontalBox* Box = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("Box"));
		Box->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Box->bIsVariable = true;
		UBorderSlot* BoxSlot = CastChecked<UBorderSlot>(Background->AddChild(Box));
		BoxSlot->SetPadding(FMargin(0.f));
		BoxSlot->SetHorizontalAlignment(HAlign_Fill);
		BoxSlot->SetVerticalAlignment(VAlign_Fill);
		UImage* Icon = T->ConstructWidget<UImage>(UImage::StaticClass(), TEXT("Icon"));
		Icon->SetBrush(SolidBrush(FLinearColor::White, FVector2D(24.f, 24.f))); // theme.notice.icon; hidden until Lua sets a texture
		Icon->SetVisibility(ESlateVisibility::Hidden);
		Icon->bIsVariable = true;
		UTextBlock* Text = PlainText(T, TEXT("Text"), TEXT(""));
		Text->SetJustification(ETextJustify::Left);
		Text->SetTextOverflowPolicy(ETextOverflowPolicy::Ellipsis);
		Text->SetClipping(EWidgetClipping::ClipToBounds);
		Text->SetAutoWrapText(false);
		UHorizontalBox* Action = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("Action"));
		Action->SetVisibility(ESlateVisibility::Collapsed);
		Action->bIsVariable = true;
		for (UWidget* W : {static_cast<UWidget*>(Icon), static_cast<UWidget*>(Text), static_cast<UWidget*>(Action)})
		{
			UHorizontalBoxSlot* S = CastChecked<UHorizontalBoxSlot>(Box->AddChild(W));
			S->SetPadding(FMargin(W == Icon ? 0.f : (W == Action ? 10.f : 0.f), 0.f, W == Icon ? 10.f : 0.f, 0.f));
			S->SetHorizontalAlignment(HAlign_Fill);
			S->SetVerticalAlignment(W == Action ? VAlign_Fill : VAlign_Center);
			if (W == Text) S->SetSize(FSlateChildSize(ESlateSizeRule::Fill));
		}
		for (const TCHAR* W : {TEXT("Frame"), TEXT("Background"), TEXT("Box"), TEXT("Icon"), TEXT("Text"), TEXT("Action")}) WBP->OnVariableAdded(W);
		FFunc SetTag = AddTag(WBP);
		if (!Compile(WBP)) return nullptr;
		FillTag(WBP, SetTag);
		if (!Compile(WBP)) return nullptr;
		const bool bTag = WBP->GeneratedClass->FindFunctionByName(TEXT("SetTag"), EIncludeSuperFlag::ExcludeSuper) != nullptr;
		UE_LOG(LogCoreGen, Display, TEXT("NOTICE %s SetTag=%s"), *WBP->GetPathName(), bTag ? TEXT("true") : TEXT("false"));
		if (!bTag) { UE_LOG(LogCoreGen, Error, TEXT("NOTICE: SetTag did not compile into the class")); return nullptr; }
		if (!Save(WBP)) return nullptr;
		return WBP;
	}

	// ---------------------------------------------------------------- UI design system story 9 (CAP-1): the new kinds
	// Each widget carries the tag (SetTag, CoreTag) and only the setters Lua can't reach through UMG's own functions: a
	// brush (a Box of a material, a flat RoundedBox with an outline), a style struct (a Button's, a ProgressBar's, a
	// CircularThrobber's piece image) or geometry. Texts, fonts, colours, images, sizes and visibility Lua sets through the
	// UMG widgets' own UFunctions (as notice.lua does). No look value is baked beyond the generator's neutral defaults.

	/** A Box brush of Resource (None: a solid quad) tinted Tint (a LinearColor pin), SizeX x SizeY, Margin all round. */
	UEdGraphPin* TintedBoxOf(FGraph& G, UEdGraphPin* Resource, UEdGraphPin* Tint, UEdGraphPin* SizeX, UEdGraphPin* SizeY, UEdGraphPin* Margin)
	{
		return BrushOf(G, {{FName(TEXT("ResourceObject")), Resource}, {GET_MEMBER_NAME_CHECKED(FSlateBrush, TintColor), SlateColorOf(G, Tint)},
			{GET_MEMBER_NAME_CHECKED(FSlateBrush, ImageSize), Vec2Of(G, SizeX, SizeY)},
			{GET_MEMBER_NAME_CHECKED(FSlateBrush, Margin), MarginOf(G, Margin, Margin, Margin, Margin)}},
			{{GET_MEMBER_NAME_CHECKED(FSlateBrush, DrawAs), TEXT("Box")}});
	}
	/** An Image brush of Resource (None: a solid quad) tinted Tint (a LinearColor pin). */
	UEdGraphPin* TintedImageOf(FGraph& G, UEdGraphPin* Resource, UEdGraphPin* Tint)
	{
		return BrushOf(G, {{FName(TEXT("ResourceObject")), Resource}, {GET_MEMBER_NAME_CHECKED(FSlateBrush, TintColor), SlateColorOf(G, Tint)}},
			{{GET_MEMBER_NAME_CHECKED(FSlateBrush, DrawAs), TEXT("Image")}});
	}
	/** A Self node's output pin (the widget the graph runs on). */
	UEdGraphPin* SelfPin(FGraph& G)
	{
		FGraphNodeCreator<UK2Node_Self> C(*G.G);
		UK2Node_Self* N = C.CreateNode(false);
		G.Place(N);
		C.Finalize();
		return G.Pin(N, PN_Self);
	}

	/**
	 * StyleBox(Target: Button, NMat, HMat: Object, per state S in N (normal), H (hovered), P (pressed), D (disabled): SR,
	 * SG, SB, SA (the tint), SizeX, SizeY, Margin, Shift): Target's current style with Normal and Disabled NMat, Hovered
	 * and Pressed HMat, each a Box of SizeX x SizeY with Margin all round in its state's tint (the game's worn strip and
	 * selection material, docs/game-ui-components.md 3.3); its foregrounds, padding and sounds kept, PressedPadding =
	 * NormalPadding moved Shift down; then SetStyle and SetBackgroundColor(white). The nightmare counterpart of
	 * StyleFlat; it reads and writes only Target.
	 */
	FFunc AddStyleBox(UBlueprint* BP)
	{
		FParams In = {{TEXT("Target"), ObjT(UButton::StaticClass())}, {TEXT("NMat"), ObjT(UObject::StaticClass())}, {TEXT("HMat"), ObjT(UObject::StaticClass())}};
		for (const TCHAR* S : {TEXT("N"), TEXT("H"), TEXT("P"), TEXT("D")})
		{
			for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")}) In.Add({FName(FString(S) + Ch), RealT()});
		}
		for (const TCHAR* N : {TEXT("SizeX"), TEXT("SizeY"), TEXT("Margin"), TEXT("Shift")}) In.Add({FName(N), RealT()});
		return AddFunction(BP, TEXT("StyleBox"), In, {});
	}
	void FillStyleBox(UBlueprint* BP, const FFunc& F)
	{
		FGraph G(BP, F.G);
		UEdGraphPin* Target = G.Pin(F.Entry, TEXT("Target"));
		FGraphNodeCreator<UK2Node_VariableGet> GC(*G.G);
		UK2Node_VariableGet* GetStyle = GC.CreateNode(false);
		GetStyle->VariableReference.SetExternalMember(TEXT("WidgetStyle"), UButton::StaticClass());
		G.Place(GetStyle);
		GC.Finalize();
		G.Link(Target, G.Pin(GetStyle, PN_Self));
		UK2Node_BreakStruct* Br = BreakOf(G, FButtonStyle::StaticStruct(), G.Pin(GetStyle, TEXT("WidgetStyle")));
		UEdGraphPin* SX = G.Pin(F.Entry, TEXT("SizeX"));
		UEdGraphPin* SY = G.Pin(F.Entry, TEXT("SizeY"));
		UEdGraphPin* Mg = G.Pin(F.Entry, TEXT("Margin"));
		TMap<FName, UEdGraphPin*> Set;
		Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, Normal), TintedBoxOf(G, G.Pin(F.Entry, TEXT("NMat")), ColorPin(G, F.Entry, TEXT("N")), SX, SY, Mg));
		Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, Hovered), TintedBoxOf(G, G.Pin(F.Entry, TEXT("HMat")), ColorPin(G, F.Entry, TEXT("H")), SX, SY, Mg));
		Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, Pressed), TintedBoxOf(G, G.Pin(F.Entry, TEXT("HMat")), ColorPin(G, F.Entry, TEXT("P")), SX, SY, Mg));
		Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, Disabled), TintedBoxOf(G, G.Pin(F.Entry, TEXT("NMat")), ColorPin(G, F.Entry, TEXT("D")), SX, SY, Mg));
		UK2Node_BreakStruct* Pad = BreakOf(G, FMargin::StaticStruct(), Br->FindPinChecked(GET_MEMBER_NAME_CHECKED(FButtonStyle, NormalPadding), EGPD_Output));
		UK2Node_CallFunction* Down = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Add_DoubleDouble));
		G.Link(Pad->FindPinChecked(GET_MEMBER_NAME_CHECKED(FMargin, Top), EGPD_Output), G.Pin(Down, TEXT("A")));
		G.Link(F.Entry, TEXT("Shift"), Down, TEXT("B"));
		UK2Node_CallFunction* Up = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Subtract_DoubleDouble));
		G.Link(Pad->FindPinChecked(GET_MEMBER_NAME_CHECKED(FMargin, Bottom), EGPD_Output), G.Pin(Up, TEXT("A")));
		G.Link(F.Entry, TEXT("Shift"), Up, TEXT("B"));
		Set.Add(GET_MEMBER_NAME_CHECKED(FButtonStyle, PressedPadding), MarginOf(G, Pad->FindPinChecked(GET_MEMBER_NAME_CHECKED(FMargin, Left), EGPD_Output),
			G.Pin(Down, PN_Ret), Pad->FindPinChecked(GET_MEMBER_NAME_CHECKED(FMargin, Right), EGPD_Output), G.Pin(Up, PN_Ret)));
		UEdGraphPin* Style = MakeFromBreak(G, FButtonStyle::StaticStruct(), Br, Set);
		UK2Node_CallFunction* SetS = G.Call(UButton::StaticClass(), GET_FUNCTION_NAME_CHECKED(UButton, SetStyle));
		G.Link(Target, G.Pin(SetS, PN_Self));
		G.Link(Style, G.Pin(SetS, TEXT("InStyle")));
		UK2Node_CallFunction* Tint = G.Call(UButton::StaticClass(), GET_FUNCTION_NAME_CHECKED(UButton, SetBackgroundColor));
		G.Link(Target, G.Pin(Tint, PN_Self));
		G.Link(ConstColor(G, 1.f, 1.f, 1.f, 1.f), PN_Ret, Tint, TEXT("InBackgroundColor"));
		G.Chain({F.Entry, SetS, Tint});
	}

	/** Name(FR, FG, FB, FA, OR, OG, OB, OA, OW): Var.SetBrush(a flat RoundedBox of F, the outline O at OW, radius 0), white. */
	FFunc AddFlatLook(UBlueprint* BP, const TCHAR* Name)
	{
		FParams In;
		for (const TCHAR* P : {TEXT("F"), TEXT("O")})
		{
			for (const TCHAR* Ch : {TEXT("R"), TEXT("G"), TEXT("B"), TEXT("A")}) In.Add({FName(FString(P) + Ch), RealT()});
		}
		In.Add({TEXT("OW"), RealT()});
		return AddFunction(BP, Name, In, {});
	}
	void FillFlatLook(UBlueprint* BP, const FFunc& F, FName Var)
	{
		FGraph G(BP, F.G);
		UK2Node_VariableGet* GetB = G.Get(Var);
		UEdGraphPin* Brush = FlatBrushOf(G, ColorPin(G, F.Entry, TEXT("F")), ColorPin(G, F.Entry, TEXT("O")), G.Pin(F.Entry, TEXT("OW")), nullptr);
		UK2Node_CallFunction* SetBrush = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetBrush));
		G.Link(GetB, Var, SetBrush, PN_Self);
		G.Link(Brush, G.Pin(SetBrush, TEXT("InBrush")));
		UK2Node_CallFunction* SetColor = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetBrushColor));
		G.Link(GetB, Var, SetColor, PN_Self);
		G.Link(ConstColor(G, 1.f, 1.f, 1.f, 1.f), PN_Ret, SetColor, TEXT("InBrushColor"));
		G.Chain({F.Entry, SetBrush, SetColor});
	}

	/** A Button with a transparent face (Lua styles it with StyleBox or StyleFlat), padding 0. */
	UButton* BareButton(UWidgetTree* T, const TCHAR* Name)
	{
		UButton* Btn = T->ConstructWidget<UButton>(UButton::StaticClass(), Name);
		FButtonStyle St;
		const FLinearColor None(1.f, 1.f, 1.f, 0.f);
		St.SetNormal(SolidBrush(None));
		St.SetHovered(SolidBrush(None));
		St.SetPressed(SolidBrush(None));
		St.SetDisabled(SolidBrush(None));
		St.SetNormalPadding(FMargin(0.f));
		St.SetPressedPadding(FMargin(0.f));
		Btn->SetStyle(St);
		Btn->bIsVariable = true;
		return Btn;
	}
	UImage* PlainImage(UWidgetTree* T, const TCHAR* Name, FVector2D Size, float Alpha)
	{
		UImage* Img = T->ConstructWidget<UImage>(UImage::StaticClass(), Name);
		Img->SetBrush(SolidBrush(FLinearColor::White, Size));
		Img->SetColorAndOpacity(FLinearColor(1.f, 1.f, 1.f, Alpha));
		Img->SetVisibility(ESlateVisibility::HitTestInvisible);
		Img->bIsVariable = true;
		return Img;
	}
	/** True when every name is a function of WBP's class (logged as "<What> <path> functions=..."); an error otherwise. */
	bool HasFunctions(UWidgetBlueprint* WBP, const TCHAR* What, std::initializer_list<FString> Names)
	{
		bool bAll = true;
		for (const FString& Fn : Names) bAll &= WBP->GeneratedClass->FindFunctionByName(FName(Fn), EIncludeSuperFlag::ExcludeSuper) != nullptr;
		UE_LOG(LogCoreGen, Display, TEXT("%s %s functions=%s"), What, *WBP->GetPathName(), bAll ? TEXT("true") : TEXT("false"));
		if (!bAll) UE_LOG(LogCoreGen, Error, TEXT("%s: a function did not compile into the class"), What);
		return bAll;
	}

	/**
	 * WBP_<Core>Dropdown (core.ui.dropdown, the closed control): SizeBox "Box" (Lua sets its size) -> Button "Btn"
	 * (transparent until Lua styles it; focusable) -> HorizontalBox "Content" -> [TextBlock "Value" (fills, one line,
	 * ellipsis), TextBlock "Count", Image "Chevron" (16 x 16, hidden until Lua gives it a texture)]. Functions:
	 *   SetTag(NewTag: String)                  CoreTag = NewTag
	 *   SetSounds(Pressed, Hovered: SoundBase)  Btn's sounds (UI design system story 2)
	 *   StyleFlat(Target: Button, ...)          story 8's flat state styles, on Btn (nucleus)
	 *   StyleBox(Target: Button, NMat, HMat, ...)   the game's strip and selection material per state, on Btn (nightmare)
	 *   ViewportBox(Frac: Vector2D) -> Vector2D the point Frac of the control ((0,0) top left, (1,1) bottom right) in
	 *                                           viewport units (USlateBlueprintLibrary LocalToViewport's ViewportPosition,
	 *                                           the space a viewport widget is placed in): Lua places the open list there.
	 *                                           One Vector2D return per call, the shape proven from Lua (_RectIn)
	 *   <Core>_OnDropdownClicked()              ClickCount += 1; Btn.OnClicked calls it and nothing else (each
	 *                                           dependent's Lua post-hooks it by full path, story 15's click pattern)
	 */
	UWidgetBlueprint* BuildDropdown(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sDropdown"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		const FString ClickFn = Core + TEXT("_OnDropdownClicked");
		CheckNames({TEXT("SetTag"), TEXT("SetSounds"), TEXT("StyleFlat"), TEXT("StyleBox"), TEXT("ViewportBox"), *ClickFn});
		UWidgetTree* T = WBP->WidgetTree;
		USizeBox* Box = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("Box"));
		Box->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Box->bIsVariable = true;
		T->RootWidget = Box;
		UButton* Btn = BareButton(T, TEXT("Btn"));
		USizeBoxSlot* BtnSlot = CastChecked<USizeBoxSlot>(Box->AddChild(Btn));
		BtnSlot->SetHorizontalAlignment(HAlign_Fill);
		BtnSlot->SetVerticalAlignment(VAlign_Fill);
		UHorizontalBox* Content = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("Content"));
		Content->SetVisibility(ESlateVisibility::HitTestInvisible);
		Content->bIsVariable = true;
		UButtonSlot* ContentSlot = CastChecked<UButtonSlot>(Btn->AddChild(Content));
		ContentSlot->SetPadding(FMargin(0.f));
		ContentSlot->SetHorizontalAlignment(HAlign_Fill);
		ContentSlot->SetVerticalAlignment(VAlign_Center);
		UTextBlock* Value = PlainText(T, TEXT("Value"), TEXT(""));
		Value->SetJustification(ETextJustify::Left);
		Value->SetTextOverflowPolicy(ETextOverflowPolicy::Ellipsis);
		Value->SetClipping(EWidgetClipping::ClipToBounds);
		UTextBlock* Count = PlainText(T, TEXT("Count"), TEXT(""));
		UImage* Chevron = PlainImage(T, TEXT("Chevron"), FVector2D(16.f, 16.f), 1.f);
		Chevron->SetVisibility(ESlateVisibility::Hidden);
		for (UWidget* W : {static_cast<UWidget*>(Value), static_cast<UWidget*>(Count), static_cast<UWidget*>(Chevron)})
		{
			UHorizontalBoxSlot* S = CastChecked<UHorizontalBoxSlot>(Content->AddChild(W));
			S->SetPadding(FMargin(0.f));
			S->SetHorizontalAlignment(HAlign_Fill);
			S->SetVerticalAlignment(VAlign_Center);
			if (W == Value) S->SetSize(FSlateChildSize(ESlateSizeRule::Fill));
		}
		for (const TCHAR* W : {TEXT("Box"), TEXT("Btn"), TEXT("Content"), TEXT("Value"), TEXT("Count"), TEXT("Chevron")}) WBP->OnVariableAdded(W);
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("ClickCount"), IntT(), TEXT("0"));
		FFunc SetTag = AddTag(WBP);
		FFunc SetSounds = AddSounds(WBP);
		FFunc Flat = AddStyleFlat(WBP);
		FFunc BoxStyle = AddStyleBox(WBP);
		FFunc VBox = AddFunction(WBP, TEXT("ViewportBox"), {{TEXT("Frac"), Vec2T()}}, {{PN_Ret, Vec2T()}});
		FFunc OnClicked = AddFunction(WBP, FName(ClickFn), {}, {});
		if (!Compile(WBP)) return nullptr;
		FillTag(WBP, SetTag);
		FillButtonSounds(WBP, SetSounds, {TEXT("Btn")});
		FillStyleFlat(WBP, Flat);
		FillStyleBox(WBP, BoxStyle);
		FillCounter(WBP, OnClicked, TEXT("ClickCount"));
		{
			// ViewportBox(Frac): LocalToViewport(self, its cached geometry, LocalSize * Frac).ViewportPosition.
			FGraph G(WBP, VBox.G);
			UK2Node_CallFunction* Geo = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, GetCachedGeometry));
			G.Link(SelfPin(G), G.Pin(Geo, PN_Self));
			UK2Node_CallFunction* Size = G.Call(USlateBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(USlateBlueprintLibrary, GetLocalSize));
			G.Link(Geo, PN_Ret, Size, TEXT("Geometry"));
			UK2Node_CallFunction* Mul = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Multiply_Vector2DVector2D));
			G.Link(Size, PN_Ret, Mul, TEXT("A"));
			G.Link(VBox.Entry, TEXT("Frac"), Mul, TEXT("B"));
			UK2Node_CallFunction* VP = G.Call(USlateBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(USlateBlueprintLibrary, LocalToViewport));
			if (UEdGraphPin* WC = VP->FindPin(TEXT("WorldContextObject")))
			{
				if (!WC->bHidden) G.Link(SelfPin(G), WC);
			}
			G.Link(Geo, PN_Ret, VP, TEXT("Geometry"));
			G.Link(Mul, PN_Ret, VP, TEXT("LocalCoordinate"));
			G.Link(VP, TEXT("ViewportPosition"), VBox.Result, PN_Ret);
			G.Chain({VBox.Entry, Geo, Size, Mul, VP, VBox.Result});
		}
		{
			UEdGraph* EG = FBlueprintEditorUtils::FindEventGraph(WBP);
			ClearGraph(WBP, EG);
			FGraph G(WBP, EG);
			UK2Node_ComponentBoundEvent* Clicked = BindEvent(WBP, EG, G, TEXT("Btn"), UButton::StaticClass(), TEXT("OnClicked"));
			G.Chain({Clicked, G.CallSelf(FName(ClickFn))});
		}
		if (!Compile(WBP)) return nullptr;
		if (!HasFunctions(WBP, TEXT("DROPDOWN"), {ClickFn, FString(TEXT("ViewportBox")), FString(TEXT("StyleBox")), FString(TEXT("StyleFlat"))})) return nullptr;
		if (!Save(WBP)) return nullptr;
		return WBP;
	}

	/**
	 * WBP_<Core>Option (one option of a drop-down's open list, an internal kind): SizeBox "Box" -> Button "Btn"
	 * (transparent until styled; focusable) -> Overlay "Layers" -> [Image "Band" (fills; alpha 0: the focused or current
	 * band), Image "Bar" (left, 2 wide; alpha 0: the focused accent bar), Border "Outline" (fills; no brush: the current
	 * option's outline, SetOutline), HorizontalBox "Content" -> [Image "TickMark" (16 x 16, hidden), TextBlock "Label" (fills,
	 * ellipsis), TextBlock "Count"]]. Functions: SetTag, SetSounds, StyleFlat, StyleBox (as the drop-down's),
	 *   SetOutline(FR, FG, FB, FA, OR, OG, OB, OA, OW)   Outline's brush (a flat RoundedBox, radius 0)
	 *   <Core>_OnOptionClicked()                ClickCount += 1; Btn.OnClicked calls it
	 */
	UWidgetBlueprint* BuildOption(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sOption"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		const FString ClickFn = Core + TEXT("_OnOptionClicked");
		CheckNames({TEXT("SetTag"), TEXT("SetSounds"), TEXT("StyleFlat"), TEXT("StyleBox"), TEXT("SetOutline"), *ClickFn});
		UWidgetTree* T = WBP->WidgetTree;
		USizeBox* Box = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("Box"));
		Box->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Box->bIsVariable = true;
		T->RootWidget = Box;
		UButton* Btn = BareButton(T, TEXT("Btn"));
		USizeBoxSlot* BtnSlot = CastChecked<USizeBoxSlot>(Box->AddChild(Btn));
		BtnSlot->SetHorizontalAlignment(HAlign_Fill);
		BtnSlot->SetVerticalAlignment(VAlign_Fill);
		UOverlay* Layers = T->ConstructWidget<UOverlay>(UOverlay::StaticClass(), TEXT("Layers"));
		Layers->SetVisibility(ESlateVisibility::HitTestInvisible);
		Layers->bIsVariable = true;
		UButtonSlot* LayersSlot = CastChecked<UButtonSlot>(Btn->AddChild(Layers));
		LayersSlot->SetPadding(FMargin(0.f));
		LayersSlot->SetHorizontalAlignment(HAlign_Fill);
		LayersSlot->SetVerticalAlignment(VAlign_Fill);
		UImage* Band = PlainImage(T, TEXT("Band"), FVector2D(8.f, 8.f), 0.f);
		UImage* Bar = PlainImage(T, TEXT("Bar"), FVector2D(2.f, 8.f), 0.f);
		UBorder* Outline = T->ConstructWidget<UBorder>(UBorder::StaticClass(), TEXT("Outline"));
		{
			FSlateBrush NoDraw;
			NoDraw.DrawAs = ESlateBrushDrawType::NoDrawType;
			Outline->SetBrush(NoDraw);
		}
		Outline->SetPadding(FMargin(0.f));
		Outline->SetVisibility(ESlateVisibility::HitTestInvisible);
		Outline->bIsVariable = true;
		UHorizontalBox* Content = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("Content"));
		Content->SetVisibility(ESlateVisibility::HitTestInvisible);
		Content->bIsVariable = true;
		for (UWidget* W : {static_cast<UWidget*>(Band), static_cast<UWidget*>(Bar), static_cast<UWidget*>(Outline), static_cast<UWidget*>(Content)})
		{
			UOverlaySlot* S = CastChecked<UOverlaySlot>(Layers->AddChild(W));
			S->SetHorizontalAlignment(W == Bar ? HAlign_Left : HAlign_Fill);
			S->SetVerticalAlignment(W == Content ? VAlign_Center : VAlign_Fill);
		}
		UImage* Tick = PlainImage(T, TEXT("TickMark"), FVector2D(16.f, 16.f), 1.f); // not "Tick": UUserWidget has a function Tick
		Tick->SetVisibility(ESlateVisibility::Hidden);
		UTextBlock* Label = PlainText(T, TEXT("Label"), TEXT(""));
		Label->SetJustification(ETextJustify::Left);
		Label->SetTextOverflowPolicy(ETextOverflowPolicy::Ellipsis);
		Label->SetClipping(EWidgetClipping::ClipToBounds);
		UTextBlock* Count = PlainText(T, TEXT("Count"), TEXT(""));
		for (UWidget* W : {static_cast<UWidget*>(Tick), static_cast<UWidget*>(Label), static_cast<UWidget*>(Count)})
		{
			UHorizontalBoxSlot* S = CastChecked<UHorizontalBoxSlot>(Content->AddChild(W));
			S->SetPadding(FMargin(0.f));
			S->SetHorizontalAlignment(HAlign_Fill);
			S->SetVerticalAlignment(VAlign_Center);
			if (W == Label) S->SetSize(FSlateChildSize(ESlateSizeRule::Fill));
		}
		for (const TCHAR* W : {TEXT("Box"), TEXT("Btn"), TEXT("Layers"), TEXT("Band"), TEXT("Bar"), TEXT("Outline"), TEXT("Content"), TEXT("TickMark"),
		                       TEXT("Label"), TEXT("Count")}) WBP->OnVariableAdded(W);
		FBlueprintEditorUtils::AddMemberVariable(WBP, TEXT("ClickCount"), IntT(), TEXT("0"));
		FFunc SetTag = AddTag(WBP);
		FFunc SetSounds = AddSounds(WBP);
		FFunc Flat = AddStyleFlat(WBP);
		FFunc BoxStyle = AddStyleBox(WBP);
		FFunc SetOutline = AddFlatLook(WBP, TEXT("SetOutline"));
		FFunc OnClicked = AddFunction(WBP, FName(ClickFn), {}, {});
		if (!Compile(WBP)) return nullptr;
		FillTag(WBP, SetTag);
		FillButtonSounds(WBP, SetSounds, {TEXT("Btn")});
		FillStyleFlat(WBP, Flat);
		FillStyleBox(WBP, BoxStyle);
		FillFlatLook(WBP, SetOutline, TEXT("Outline"));
		FillCounter(WBP, OnClicked, TEXT("ClickCount"));
		{
			UEdGraph* EG = FBlueprintEditorUtils::FindEventGraph(WBP);
			ClearGraph(WBP, EG);
			FGraph G(WBP, EG);
			UK2Node_ComponentBoundEvent* Clicked = BindEvent(WBP, EG, G, TEXT("Btn"), UButton::StaticClass(), TEXT("OnClicked"));
			G.Chain({Clicked, G.CallSelf(FName(ClickFn))});
		}
		if (!Compile(WBP)) return nullptr;
		if (!HasFunctions(WBP, TEXT("OPTION"), {ClickFn, FString(TEXT("SetOutline")), FString(TEXT("StyleBox")), FString(TEXT("StyleFlat"))})) return nullptr;
		if (!Save(WBP)) return nullptr;
		return WBP;
	}

	/**
	 * WBP_<Core>FilterLine (core.ui.filterline): Border "Background" (transparent) -> HorizontalBox "Box" -> [TextBlock
	 * "Pre", "Shown", "Mid", "Total", "Post" (SHOWING {n} OF {total} in parts: the numbers in their own face), HorizontalBox
	 * "Plates" -> [Border "Plate0".."Plate7" -> TextBlock "PlateText0".."PlateText7", Border "More" -> TextBlock
	 * "MoreText"] (each collapsed until Lua shows it), HorizontalBox "Action" (collapsed; core's CLEAR button goes in it)].
	 * Functions:
	 *   SetTag(NewTag: String)                  CoreTag = NewTag
	 *   SetPlates(Material: Object, R, G, B, A, SizeX, SizeY, Margin: Float)   every plate's brush: Material (None: a
	 *                                           solid quad) as a Box of SizeX x SizeY, Margin all round, tinted (R, G, B, A)
	 */
	UWidgetBlueprint* BuildFilterLine(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sFilterLine"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		CheckNames({TEXT("SetTag"), TEXT("SetPlates")});
		UWidgetTree* T = WBP->WidgetTree;
		UBorder* Background = RootBackground(T);
		T->RootWidget = Background;
		UHorizontalBox* Box = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("Box"));
		Box->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Box->bIsVariable = true;
		UBorderSlot* BoxSlot = CastChecked<UBorderSlot>(Background->AddChild(Box));
		BoxSlot->SetPadding(FMargin(0.f));
		BoxSlot->SetHorizontalAlignment(HAlign_Fill);
		BoxSlot->SetVerticalAlignment(VAlign_Center);
		TArray<const TCHAR*> Names = {TEXT("Background"), TEXT("Box")};
		for (const TCHAR* N : {TEXT("Pre"), TEXT("Shown"), TEXT("Mid"), TEXT("Total"), TEXT("Post")})
		{
			UTextBlock* Tx = PlainText(T, N, TEXT(""));
			UHorizontalBoxSlot* S = CastChecked<UHorizontalBoxSlot>(Box->AddChild(Tx));
			S->SetPadding(FMargin(0.f));
			S->SetVerticalAlignment(VAlign_Center);
			Names.Add(N);
		}
		UHorizontalBox* Plates = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("Plates"));
		Plates->SetVisibility(ESlateVisibility::SelfHitTestInvisible);
		Plates->bIsVariable = true;
		{
			UHorizontalBoxSlot* S = CastChecked<UHorizontalBoxSlot>(Box->AddChild(Plates));
			S->SetPadding(FMargin(0.f));
			S->SetVerticalAlignment(VAlign_Center);
		}
		Names.Add(TEXT("Plates"));
		static const TCHAR* PlateNames[9] = {TEXT("Plate0"), TEXT("Plate1"), TEXT("Plate2"), TEXT("Plate3"), TEXT("Plate4"), TEXT("Plate5"),
			TEXT("Plate6"), TEXT("Plate7"), TEXT("More")};
		static const TCHAR* TextNames[9] = {TEXT("PlateText0"), TEXT("PlateText1"), TEXT("PlateText2"), TEXT("PlateText3"), TEXT("PlateText4"),
			TEXT("PlateText5"), TEXT("PlateText6"), TEXT("PlateText7"), TEXT("MoreText")};
		for (int32 I = 0; I < 9; ++I)
		{
			UBorder* P = T->ConstructWidget<UBorder>(UBorder::StaticClass(), PlateNames[I]);
			P->SetBrushColor(FLinearColor::White);
			P->SetPadding(FMargin(0.f));
			P->SetVisibility(ESlateVisibility::Collapsed);
			P->bIsVariable = true;
			UHorizontalBoxSlot* S = CastChecked<UHorizontalBoxSlot>(Plates->AddChild(P));
			S->SetPadding(FMargin(0.f));
			S->SetVerticalAlignment(VAlign_Center);
			UTextBlock* Tx = PlainText(T, TextNames[I], TEXT(""));
			UBorderSlot* TS = CastChecked<UBorderSlot>(P->AddChild(Tx));
			TS->SetPadding(FMargin(0.f));
			TS->SetHorizontalAlignment(HAlign_Center);
			TS->SetVerticalAlignment(VAlign_Center);
			Names.Add(PlateNames[I]);
			Names.Add(TextNames[I]);
		}
		UHorizontalBox* Action = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("Action"));
		Action->SetVisibility(ESlateVisibility::Collapsed);
		Action->bIsVariable = true;
		{
			UHorizontalBoxSlot* S = CastChecked<UHorizontalBoxSlot>(Box->AddChild(Action));
			S->SetPadding(FMargin(0.f));
			S->SetVerticalAlignment(VAlign_Center);
		}
		Names.Add(TEXT("Action"));
		for (const TCHAR* W : Names) WBP->OnVariableAdded(W);
		FFunc SetTag = AddTag(WBP);
		FFunc SetPlates = AddFunction(WBP, TEXT("SetPlates"), {{TEXT("Material"), ObjT(UObject::StaticClass())}, {TEXT("R"), RealT()},
			{TEXT("G"), RealT()}, {TEXT("B"), RealT()}, {TEXT("A"), RealT()}, {TEXT("SizeX"), RealT()}, {TEXT("SizeY"), RealT()}, {TEXT("Margin"), RealT()}}, {});
		if (!Compile(WBP)) return nullptr;
		FillTag(WBP, SetTag);
		{
			FGraph G(WBP, SetPlates.G);
			UEdGraphPin* Brush = TintedBoxOf(G, G.Pin(SetPlates.Entry, TEXT("Material")), ColorPin(G, SetPlates.Entry, TEXT("")),
				G.Pin(SetPlates.Entry, TEXT("SizeX")), G.Pin(SetPlates.Entry, TEXT("SizeY")), G.Pin(SetPlates.Entry, TEXT("Margin")));
			TArray<UEdGraphNode*> Seq = {SetPlates.Entry};
			for (int32 I = 0; I < 9; ++I)
			{
				UK2Node_VariableGet* GetP = G.Get(PlateNames[I]);
				UK2Node_CallFunction* SetBrush = G.Call(UBorder::StaticClass(), GET_FUNCTION_NAME_CHECKED(UBorder, SetBrush));
				G.Link(GetP, PlateNames[I], SetBrush, PN_Self);
				G.Link(Brush, G.Pin(SetBrush, TEXT("InBrush")));
				Seq.Add(SetBrush);
			}
			for (int32 I = 1; I < Seq.Num(); ++I) G.Link(Seq[I - 1], PN_Then, Seq[I], PN_Exec);
		}
		if (!Compile(WBP)) return nullptr;
		if (!HasFunctions(WBP, TEXT("FILTERLINE"), {FString(TEXT("SetTag")), FString(TEXT("SetPlates"))})) return nullptr;
		if (!Save(WBP)) return nullptr;
		return WBP;
	}

	/**
	 * WBP_<Core>Badge (core.ui.badge): Border "Background" (Lua's padding) -> TextBlock "Text". Functions:
	 *   SetTag(NewTag: String)                  CoreTag = NewTag
	 *   SetBadgeLook(FR, FG, FB, FA, OR, OG, OB, OA, OW)   Background's brush: a flat RoundedBox of F, the outline O at OW
	 */
	UWidgetBlueprint* BuildBadge(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sBadge"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		CheckNames({TEXT("SetTag"), TEXT("SetBadgeLook")});
		UWidgetTree* T = WBP->WidgetTree;
		UBorder* Background = RootBackground(T);
		T->RootWidget = Background;
		UTextBlock* Text = PlainText(T, TEXT("Text"), TEXT(""));
		UBorderSlot* TS = CastChecked<UBorderSlot>(Background->AddChild(Text));
		TS->SetPadding(FMargin(0.f));
		TS->SetHorizontalAlignment(HAlign_Center);
		TS->SetVerticalAlignment(VAlign_Center);
		for (const TCHAR* W : {TEXT("Background"), TEXT("Text")}) WBP->OnVariableAdded(W);
		FFunc SetTag = AddTag(WBP);
		FFunc SetLook = AddFlatLook(WBP, TEXT("SetBadgeLook"));
		if (!Compile(WBP)) return nullptr;
		FillTag(WBP, SetTag);
		FillFlatLook(WBP, SetLook, TEXT("Background"));
		if (!Compile(WBP)) return nullptr;
		if (!HasFunctions(WBP, TEXT("BADGE"), {FString(TEXT("SetTag")), FString(TEXT("SetBadgeLook"))})) return nullptr;
		if (!Save(WBP)) return nullptr;
		return WBP;
	}

	/**
	 * WBP_<Core>Progress (core.ui.progress): SizeBox "Frame" (Lua's width and height) -> Overlay "Layers" -> [ProgressBar
	 * "Bar" (the bar mode), HorizontalBox "Steps" (collapsed; the step mode) -> Image "Seg0".."Seg9" (collapsed past
	 * steps; each fills its share)]. Functions:
	 *   SetTag(NewTag: String)                  CoreTag = NewTag
	 *   SetBarLook(Track, Fill: Object, TR, TG, TB, TA, FR, FG, FB, FA: Float)   Bar's WidgetStyle (set through the
	 *                                           property: it has a C++ setter): BackgroundImage Track (None: a solid
	 *                                           quad) tinted T, FillImage Fill tinted F, both drawn as Image
	 * Lua sets Bar's percent (SetPercent) and each segment's texture, colour, padding and visibility.
	 */
	UWidgetBlueprint* BuildProgress(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sProgress"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		CheckNames({TEXT("SetTag"), TEXT("SetBarLook")});
		UWidgetTree* T = WBP->WidgetTree;
		USizeBox* Frame = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("Frame"));
		Frame->SetVisibility(ESlateVisibility::HitTestInvisible);
		Frame->bIsVariable = true;
		T->RootWidget = Frame;
		UOverlay* Layers = T->ConstructWidget<UOverlay>(UOverlay::StaticClass(), TEXT("Layers"));
		Layers->SetVisibility(ESlateVisibility::HitTestInvisible);
		USizeBoxSlot* LS = CastChecked<USizeBoxSlot>(Frame->AddChild(Layers));
		LS->SetHorizontalAlignment(HAlign_Fill);
		LS->SetVerticalAlignment(VAlign_Fill);
		UProgressBar* Bar = T->ConstructWidget<UProgressBar>(UProgressBar::StaticClass(), TEXT("Bar"));
		Bar->SetPercent(0.f);
		Bar->SetVisibility(ESlateVisibility::HitTestInvisible);
		Bar->bIsVariable = true;
		UHorizontalBox* Steps = T->ConstructWidget<UHorizontalBox>(UHorizontalBox::StaticClass(), TEXT("Steps"));
		Steps->SetVisibility(ESlateVisibility::Collapsed);
		Steps->bIsVariable = true;
		for (UWidget* W : {static_cast<UWidget*>(Bar), static_cast<UWidget*>(Steps)})
		{
			UOverlaySlot* S = CastChecked<UOverlaySlot>(Layers->AddChild(W));
			S->SetHorizontalAlignment(HAlign_Fill);
			S->SetVerticalAlignment(VAlign_Fill);
		}
		TArray<FString> Names = {TEXT("Frame"), TEXT("Layers"), TEXT("Bar"), TEXT("Steps")};
		for (int32 I = 0; I < 10; ++I)
		{
			const FString N = FString::Printf(TEXT("Seg%d"), I);
			UImage* Img = PlainImage(T, *N, FVector2D(8.f, 8.f), 1.f);
			Img->SetVisibility(ESlateVisibility::Collapsed);
			UHorizontalBoxSlot* S = CastChecked<UHorizontalBoxSlot>(Steps->AddChild(Img));
			S->SetPadding(FMargin(0.f));
			S->SetSize(FSlateChildSize(ESlateSizeRule::Fill));
			S->SetHorizontalAlignment(HAlign_Fill);
			S->SetVerticalAlignment(VAlign_Fill);
			Names.Add(N);
		}
		for (const FString& W : Names) WBP->OnVariableAdded(FName(W));
		FFunc SetTag = AddTag(WBP);
		FFunc SetLook = AddFunction(WBP, TEXT("SetBarLook"), {{TEXT("Track"), ObjT(UObject::StaticClass())}, {TEXT("Fill"), ObjT(UObject::StaticClass())},
			{TEXT("TR"), RealT()}, {TEXT("TG"), RealT()}, {TEXT("TB"), RealT()}, {TEXT("TA"), RealT()},
			{TEXT("FR"), RealT()}, {TEXT("FG"), RealT()}, {TEXT("FB"), RealT()}, {TEXT("FA"), RealT()}}, {});
		if (!Compile(WBP)) return nullptr;
		FillTag(WBP, SetTag);
		{
			FGraph G(WBP, SetLook.G);
			UK2Node_MakeStruct* St = G.MakeStruct(FProgressBarStyle::StaticStruct());
			G.Link(TintedImageOf(G, G.Pin(SetLook.Entry, TEXT("Track")), ColorPin(G, SetLook.Entry, TEXT("T"))),
				G.Pin(St, GET_MEMBER_NAME_CHECKED(FProgressBarStyle, BackgroundImage)));
			G.Link(TintedImageOf(G, G.Pin(SetLook.Entry, TEXT("Fill")), ColorPin(G, SetLook.Entry, TEXT("F"))),
				G.Pin(St, GET_MEMBER_NAME_CHECKED(FProgressBarStyle, FillImage)));
			FGraphNodeCreator<UK2Node_VariableSet> SC(*G.G);
			UK2Node_VariableSet* SetStyle = SC.CreateNode(false);
			SetStyle->VariableReference.SetExternalMember(TEXT("WidgetStyle"), UProgressBar::StaticClass());
			G.Place(SetStyle);
			SC.Finalize();
			UK2Node_VariableGet* GetBar = G.Get(TEXT("Bar"));
			G.Link(GetBar, TEXT("Bar"), SetStyle, PN_Self);
			G.Link(G.OnlyOutput(St), G.Pin(SetStyle, TEXT("WidgetStyle")));
			G.Chain({SetLook.Entry, SetStyle});
		}
		if (!Compile(WBP)) return nullptr;
		if (!HasFunctions(WBP, TEXT("PROGRESS"), {FString(TEXT("SetTag")), FString(TEXT("SetBarLook"))})) return nullptr;
		if (!Save(WBP)) return nullptr;
		return WBP;
	}

	/**
	 * WBP_<Core>Spinner (core.ui.spinner): SizeBox "Frame" -> CircularThrobber "Throbber". Functions:
	 *   SetTag(NewTag: String)                  CoreTag = NewTag
	 *   SetThrobberLook(R, G, B, A, OR, OG, OB, OA, OW, Size: Float, Round: Bool)   Throbber's piece image (set through
	 *                                           the property: it has a C++ setter): a RoundedBox Size x Size tinted
	 *                                           (R, G, B, A), outlined O at OW; Round: a dot (half-height radius), else
	 *                                           the menus' corner radius 3 (docs/game-ui-components.md 3.15)
	 * Lua sets the pieces, the period and the radius (the throbber's own UFunctions).
	 */
	UWidgetBlueprint* BuildSpinner(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sSpinner"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		CheckNames({TEXT("SetTag"), TEXT("SetThrobberLook")});
		UWidgetTree* T = WBP->WidgetTree;
		USizeBox* Frame = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("Frame"));
		Frame->SetVisibility(ESlateVisibility::HitTestInvisible);
		Frame->bIsVariable = true;
		T->RootWidget = Frame;
		UCircularThrobber* Th = T->ConstructWidget<UCircularThrobber>(UCircularThrobber::StaticClass(), TEXT("Throbber"));
		Th->SetVisibility(ESlateVisibility::HitTestInvisible);
		Th->bIsVariable = true;
		USizeBoxSlot* S = CastChecked<USizeBoxSlot>(Frame->AddChild(Th));
		S->SetHorizontalAlignment(HAlign_Center);
		S->SetVerticalAlignment(VAlign_Center);
		for (const TCHAR* W : {TEXT("Frame"), TEXT("Throbber")}) WBP->OnVariableAdded(W);
		FFunc SetTag = AddTag(WBP);
		FFunc SetLook = AddFunction(WBP, TEXT("SetThrobberLook"), {{TEXT("R"), RealT()}, {TEXT("G"), RealT()}, {TEXT("B"), RealT()}, {TEXT("A"), RealT()},
			{TEXT("OR"), RealT()}, {TEXT("OG"), RealT()}, {TEXT("OB"), RealT()}, {TEXT("OA"), RealT()}, {TEXT("OW"), RealT()}, {TEXT("Size"), RealT()},
			{TEXT("Round"), BoolT()}}, {});
		if (!Compile(WBP)) return nullptr;
		FillTag(WBP, SetTag);
		{
			FGraph G(WBP, SetLook.G);
			UK2Node_IfThenElse* Br = G.Branch();
			G.Link(SetLook.Entry, TEXT("Round"), Br, UEdGraphSchema_K2::PN_Condition);
			G.Chain({SetLook.Entry, Br});
			for (const bool bRound : {true, false})
			{
				UK2Node_MakeStruct* O = G.MakeStruct(FSlateBrushOutlineSettings::StaticStruct());
				G.Link(SlateColorOf(G, ColorPin(G, SetLook.Entry, TEXT("O"))), G.Pin(O, GET_MEMBER_NAME_CHECKED(FSlateBrushOutlineSettings, Color)));
				G.Link(G.Pin(SetLook.Entry, TEXT("OW")), G.Pin(O, GET_MEMBER_NAME_CHECKED(FSlateBrushOutlineSettings, Width)));
				G.Default(O, GET_MEMBER_NAME_CHECKED(FSlateBrushOutlineSettings, CornerRadii), TEXT("(X=3.000000,Y=3.000000,Z=3.000000,W=3.000000)"));
				G.Default(O, GET_MEMBER_NAME_CHECKED(FSlateBrushOutlineSettings, RoundingType), bRound ? TEXT("HalfHeightRadius") : TEXT("FixedRadius"));
				G.Default(O, GET_MEMBER_NAME_CHECKED(FSlateBrushOutlineSettings, bUseBrushTransparency), TEXT("false"));
				UEdGraphPin* Size = G.Pin(SetLook.Entry, TEXT("Size"));
				UEdGraphPin* Brush = BrushOf(G, {{GET_MEMBER_NAME_CHECKED(FSlateBrush, TintColor), SlateColorOf(G, ColorPin(G, SetLook.Entry, TEXT("")))},
					{GET_MEMBER_NAME_CHECKED(FSlateBrush, OutlineSettings), G.OnlyOutput(O)}, {GET_MEMBER_NAME_CHECKED(FSlateBrush, ImageSize), Vec2Of(G, Size, Size)}},
					{{GET_MEMBER_NAME_CHECKED(FSlateBrush, DrawAs), TEXT("RoundedBox")}});
				FGraphNodeCreator<UK2Node_VariableSet> SC(*G.G);
				UK2Node_VariableSet* SetImg = SC.CreateNode(false);
				SetImg->VariableReference.SetExternalMember(TEXT("Image"), UCircularThrobber::StaticClass());
				G.Place(SetImg);
				SC.Finalize();
				UK2Node_VariableGet* GetTh = G.Get(TEXT("Throbber"));
				G.Link(GetTh, TEXT("Throbber"), SetImg, PN_Self);
				G.Link(Brush, G.Pin(SetImg, TEXT("Image")));
				G.Link(Br, bRound ? UEdGraphSchema_K2::PN_Then : UEdGraphSchema_K2::PN_Else, SetImg, PN_Exec);
			}
		}
		if (!Compile(WBP)) return nullptr;
		if (!HasFunctions(WBP, TEXT("SPINNER"), {FString(TEXT("SetTag")), FString(TEXT("SetThrobberLook"))})) return nullptr;
		if (!Save(WBP)) return nullptr;
		return WBP;
	}

	/**
	 * WBP_<Core>Tooltip (the nucleus tooltip widget; nightmare uses the game's W_ToolTip3_C): SizeBox "Frame" (Lua's
	 * maximum width) -> Border "Background" (Lua's padding) -> TextBlock "Text" (wraps). Function:
	 *   SetTipLook(FR, FG, FB, FA, OR, OG, OB, OA, OW)   Background's brush: a flat RoundedBox of F, the outline O at OW
	 */
	UWidgetBlueprint* BuildTooltip(const FString& Dir, const FString& Core)
	{
		UWidgetBlueprint* WBP = CastChecked<UWidgetBlueprint>(NewBlueprint(Dir / FString::Printf(TEXT("WBP_%sTooltip"), *Core),
			UUserWidget::StaticClass(), UWidgetBlueprint::StaticClass(), UWidgetBlueprintGeneratedClass::StaticClass()));
		CheckNames({TEXT("SetTipLook")});
		UWidgetTree* T = WBP->WidgetTree;
		USizeBox* Frame = T->ConstructWidget<USizeBox>(USizeBox::StaticClass(), TEXT("Frame"));
		Frame->SetVisibility(ESlateVisibility::HitTestInvisible);
		Frame->bIsVariable = true;
		T->RootWidget = Frame;
		UBorder* Background = RootBackground(T);
		Background->SetVisibility(ESlateVisibility::HitTestInvisible);
		USizeBoxSlot* BS = CastChecked<USizeBoxSlot>(Frame->AddChild(Background));
		BS->SetHorizontalAlignment(HAlign_Fill);
		BS->SetVerticalAlignment(VAlign_Fill);
		UTextBlock* Text = PlainText(T, TEXT("Text"), TEXT(""));
		Text->SetJustification(ETextJustify::Left);
		Text->SetAutoWrapText(true);
		UBorderSlot* TS = CastChecked<UBorderSlot>(Background->AddChild(Text));
		TS->SetPadding(FMargin(0.f));
		TS->SetHorizontalAlignment(HAlign_Fill);
		TS->SetVerticalAlignment(VAlign_Fill);
		for (const TCHAR* W : {TEXT("Frame"), TEXT("Background"), TEXT("Text")}) WBP->OnVariableAdded(W);
		FFunc SetLook = AddFlatLook(WBP, TEXT("SetTipLook"));
		if (!Compile(WBP)) return nullptr;
		FillFlatLook(WBP, SetLook, TEXT("Background"));
		if (!Compile(WBP)) return nullptr;
		if (!HasFunctions(WBP, TEXT("TOOLTIP"), {FString(TEXT("SetTipLook"))})) return nullptr;
		if (!Save(WBP)) return nullptr;
		return WBP;
	}

	/** <Core>_Call(Request) -> ReturnValue: "bp-default:" + Request. Core's Lua RegisterHooks it and replaces the result. */
	void AddChannel(UBlueprint* BP, const FString& Core)
	{
		FFunc F = AddFunction(BP, FName(Core + TEXT("_Call")), {{TEXT("Request"), StrT()}}, {{PN_Ret, StrT()}});
		FGraph G(BP, F.G);
		UK2Node_CallFunction* Cat = G.Call(UKismetStringLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetStringLibrary, Concat_StrStr));
		G.Default(Cat, TEXT("A"), TEXT("bp-default:"));
		G.Link(F.Entry, TEXT("Request"), Cat, TEXT("B"));
		G.Link(Cat, PN_Ret, F.Result, PN_Ret);
		G.Chain({F.Entry, F.Result});
	}

	/**
	 * Internal geometry functions (not public API): screen rectangles of any widget, in Slate absolute coordinates
	 * (desktop pixels), and absolute -> a widget's local space. Read from the widget's cached geometry, so a widget that
	 * has not been laid out yet reports zeros.
	 *   <Core>_AbsTopLeft(Widget)          = LocalToAbsolute(geo, (0,0))
	 *   <Core>_AbsBottomRight(Widget)      = LocalToAbsolute(geo, LocalSize(geo))
	 *   <Core>_AbsToLocal(Widget, Absolute) = AbsoluteToLocal(geo, Absolute)
	 *   <Core>_RectIn(Canvas, Widget, Frac) = AbsoluteToLocal(Canvas geo, LocalToAbsolute(Widget geo, LocalSize(Widget geo) * Frac))
	 * _RectIn (story 19, journal regions) gives a point of Widget's rectangle in Canvas's local units (canvas units):
	 * Frac (0,0) is its top-left, (1,1) its bottom-right. The measured journal regions sit inside box panels, so only
	 * geometry knows them, and FGeometry isn't usable from Lua; one Vector2D return is the shape proven from Lua.
	 */
	void AddGeometry(UBlueprint* BP, const FString& Core)
	{
		const FParams WidgetIn = {{TEXT("Widget"), ObjT(UWidget::StaticClass())}};
		{
			FFunc F = AddFunction(BP, FName(Core + TEXT("_AbsTopLeft")), WidgetIn, {{PN_Ret, Vec2T()}});
			FGraph G(BP, F.G);
			UK2Node_CallFunction* Geo = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, GetCachedGeometry));
			G.Link(F.Entry, TEXT("Widget"), Geo, PN_Self);
			UK2Node_CallFunction* Abs = G.Call(USlateBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(USlateBlueprintLibrary, LocalToAbsolute));
			G.Link(Geo, PN_Ret, Abs, TEXT("Geometry"));
			G.Default(Abs, TEXT("LocalCoordinate"), TEXT("(X=0.000000,Y=0.000000)"));
			G.Link(Abs, PN_Ret, F.Result, PN_Ret);
			G.Chain({F.Entry, Geo, Abs, F.Result});
		}
		{
			FFunc F = AddFunction(BP, FName(Core + TEXT("_AbsBottomRight")), WidgetIn, {{PN_Ret, Vec2T()}});
			FGraph G(BP, F.G);
			UK2Node_CallFunction* Geo = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, GetCachedGeometry));
			G.Link(F.Entry, TEXT("Widget"), Geo, PN_Self);
			UK2Node_CallFunction* Size = G.Call(USlateBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(USlateBlueprintLibrary, GetLocalSize));
			G.Link(Geo, PN_Ret, Size, TEXT("Geometry"));
			UK2Node_CallFunction* Abs = G.Call(USlateBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(USlateBlueprintLibrary, LocalToAbsolute));
			G.Link(Geo, PN_Ret, Abs, TEXT("Geometry"));
			G.Link(Size, PN_Ret, Abs, TEXT("LocalCoordinate"));
			G.Link(Abs, PN_Ret, F.Result, PN_Ret);
			G.Chain({F.Entry, Geo, Size, Abs, F.Result});
		}
		{
			FParams In = WidgetIn;
			In.Add({TEXT("Absolute"), Vec2T()});
			FFunc F = AddFunction(BP, FName(Core + TEXT("_AbsToLocal")), In, {{PN_Ret, Vec2T()}});
			FGraph G(BP, F.G);
			UK2Node_CallFunction* Geo = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, GetCachedGeometry));
			G.Link(F.Entry, TEXT("Widget"), Geo, PN_Self);
			UK2Node_CallFunction* Local = G.Call(USlateBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(USlateBlueprintLibrary, AbsoluteToLocal));
			G.Link(Geo, PN_Ret, Local, TEXT("Geometry"));
			G.Link(F.Entry, TEXT("Absolute"), Local, TEXT("AbsoluteCoordinate"));
			G.Link(Local, PN_Ret, F.Result, PN_Ret);
			G.Chain({F.Entry, Geo, Local, F.Result});
		}
		{
			const FParams In = {{TEXT("Canvas"), ObjT(UWidget::StaticClass())}, {TEXT("Widget"), ObjT(UWidget::StaticClass())}, {TEXT("Frac"), Vec2T()}};
			FFunc F = AddFunction(BP, FName(Core + TEXT("_RectIn")), In, {{PN_Ret, Vec2T()}});
			FGraph G(BP, F.G);
			UK2Node_CallFunction* Geo = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, GetCachedGeometry));
			G.Link(F.Entry, TEXT("Widget"), Geo, PN_Self);
			UK2Node_CallFunction* CanvasGeo = G.Call(UWidget::StaticClass(), GET_FUNCTION_NAME_CHECKED(UWidget, GetCachedGeometry));
			G.Link(F.Entry, TEXT("Canvas"), CanvasGeo, PN_Self);
			UK2Node_CallFunction* Size = G.Call(USlateBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(USlateBlueprintLibrary, GetLocalSize));
			G.Link(Geo, PN_Ret, Size, TEXT("Geometry"));
			UK2Node_CallFunction* Mul = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Multiply_Vector2DVector2D));
			G.Link(Size, PN_Ret, Mul, TEXT("A"));
			G.Link(F.Entry, TEXT("Frac"), Mul, TEXT("B"));
			UK2Node_CallFunction* Abs = G.Call(USlateBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(USlateBlueprintLibrary, LocalToAbsolute));
			G.Link(Geo, PN_Ret, Abs, TEXT("Geometry"));
			G.Link(Mul, PN_Ret, Abs, TEXT("LocalCoordinate"));
			UK2Node_CallFunction* Local = G.Call(USlateBlueprintLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(USlateBlueprintLibrary, AbsoluteToLocal));
			G.Link(CanvasGeo, PN_Ret, Local, TEXT("Geometry"));
			G.Link(Abs, PN_Ret, Local, TEXT("AbsoluteCoordinate"));
			G.Link(Local, PN_Ret, F.Result, PN_Ret);
			G.Chain({F.Entry, Geo, CanvasGeo, Size, Mul, Abs, Local, F.Result});
		}
	}

	/** /Game/Mods/<Core>/ModActor: the channel and the geometry functions. No events: core needs no BeginPlay logic. */
	UBlueprint* BuildActor(const FString& Dir, const FString& Core)
	{
		UBlueprint* BP = NewBlueprint(Dir / TEXT("ModActor"), AActor::StaticClass(), UBlueprint::StaticClass(), UBlueprintGeneratedClass::StaticClass());
		AddChannel(BP, Core);
		AddGeometry(BP, Core);
		ClearGraph(BP, FBlueprintEditorUtils::FindEventGraph(BP));
		if (!Compile(BP) || !Save(BP)) return nullptr;
		return BP;
	}

	// ---------------------------------------------------------------- core story 22 (Net-1): host replicated state

	/** Marks a member variable replicated (CPF_Net), no RepNotify. Ported from the network spike's SetVarNet. */
	void SetVarNet(UBlueprint* BP, FName Var)
	{
		const int32 I = FBlueprintEditorUtils::FindNewVariableIndex(BP, Var);
		check(I != INDEX_NONE);
		BP->NewVariables[I].PropertyFlags |= CPF_Net;
		FBlueprintEditorUtils::MarkBlueprintAsStructurallyModified(BP);
	}

	/** A setter <Core>_<Fn>(<Var>: String) that writes the member variable through a Blueprint set node. */
	FFunc AddStringSetter(UBlueprint* BP, const FString& Core, const TCHAR* Fn, FName Var)
	{
		return AddFunction(BP, FName(Core + TEXT("_") + Fn), {{Var, StrT()}}, {});
	}
	void FillStringSetter(UBlueprint* BP, const FFunc& F, FName Var)
	{
		FGraph G(BP, F.G);
		UK2Node_VariableSet* Set = G.Set(Var);
		G.Link(F.Entry, Var, Set, Var);
		G.Chain({F.Entry, Set});
	}

	/**
	 * /Game/Mods/<Core>/<Core>Net (core story 22): the host's replicated state, the first replicated class in core's pak
	 * (ModActor stays local). Replicated, always relevant; three replicated strings with no RepNotify (clients poll them):
	 *   State        the published values ("#<n>=<mod id>" headers and "<n>.<name>=<int>" entries, comma-separated)
	 *   CoreVersion  the host's core version; a client with another version ignores the actor
	 *   HostMods     the host's own mods of scope both and host-plus (lobby sync story 1): comma-separated
	 *                "<id>=<version>[/<netCompat>]@<scope>" entries
	 * set only through <Core>_NetSetState(State), <Core>_NetSetVersion(CoreVersion) and <Core>_NetSetHostMods(HostMods)
	 * (a Lua write would skip the Blueprint set path, docs/networking.md A5). Core's Lua spawns it only on the host, with
	 * no owner. No events.
	 * Public under story 18's add-only rule: names and the property list never change once released.
	 */
	UBlueprint* BuildNet(const FString& Dir, const FString& Core)
	{
		UBlueprint* BP = NewBlueprint(Dir / (Core + TEXT("Net")), AActor::StaticClass(), UBlueprint::StaticClass(), UBlueprintGeneratedClass::StaticClass());
		const FName State = TEXT("State");
		const FName Version = TEXT("CoreVersion");
		const FName HostMods = TEXT("HostMods");
		for (const FName Var : {State, Version, HostMods})
		{
			checkf(!AActor::StaticClass()->FindPropertyByName(Var), TEXT("AActor already has a property %s"), *Var.ToString());
			FBlueprintEditorUtils::AddMemberVariable(BP, Var, StrT(), TEXT(""));
			SetVarNet(BP, Var);
		}
		FFunc SetState = AddStringSetter(BP, Core, TEXT("NetSetState"), State);
		FFunc SetVersion = AddStringSetter(BP, Core, TEXT("NetSetVersion"), Version);
		FFunc SetHostMods = AddStringSetter(BP, Core, TEXT("NetSetHostMods"), HostMods);
		if (!Compile(BP)) return nullptr;
		FillStringSetter(BP, SetState, State);
		FillStringSetter(BP, SetVersion, Version);
		FillStringSetter(BP, SetHostMods, HostMods);
		ClearGraph(BP, FBlueprintEditorUtils::FindEventGraph(BP));
		if (!Compile(BP)) return nullptr;

		AActor* CDO = CastChecked<AActor>(BP->GeneratedClass->GetDefaultObject());
		// The CDO isn't initialized, so set bReplicates through its property (SetReplicates warns on pre-init actors).
		FBoolProperty* RepProp = FindFProperty<FBoolProperty>(AActor::StaticClass(), TEXT("bReplicates"));
		check(RepProp);
		RepProp->SetPropertyValue_InContainer(CDO, true);
		CDO->bAlwaysRelevant = true;
		UE_LOG(LogCoreGen, Display, TEXT("NET %sNet CDO: bReplicates=%d bAlwaysRelevant=%d"), *Core, CDO->GetIsReplicated() ? 1 : 0, CDO->bAlwaysRelevant ? 1 : 0);
		int32 NetProps = 0;
		for (TFieldIterator<FProperty> It(BP->GeneratedClass, EFieldIteratorFlags::ExcludeSuper); It; ++It)
		{
			const bool bNet = It->HasAnyPropertyFlags(CPF_Net);
			NetProps += bNet ? 1 : 0;
			UE_LOG(LogCoreGen, Display, TEXT("NET %sNet property %s net=%d repnotify=%s"), *Core, *It->GetName(), bNet ? 1 : 0, *It->RepNotifyFunc.ToString());
		}
		if (!CDO->GetIsReplicated() || !CDO->bAlwaysRelevant || NetProps != 3)
		{
			UE_LOG(LogCoreGen, Error, TEXT("NET %sNet is not set up as intended (replicated=%d alwaysRelevant=%d net properties=%d, want 1 1 3)"),
				*Core, CDO->GetIsReplicated() ? 1 : 0, CDO->bAlwaysRelevant ? 1 : 0, NetProps);
			return nullptr;
		}
		if (!Save(BP)) return nullptr;
		return BP;
	}

	// ---------------------------------------------------------------- core story 23 (Net-2): player presence

	/**
	 * /Game/Mods/<Core>/<Core>Presence (core story 23): one per client player controller, spawned by core's Lua on the
	 * host and owned by that controller, so the owning client can call its server RPC (docs/networking.md B4: the owned
	 * instance's server RPC arrives, an unowned one's is dropped). Replicated, always relevant; one replicated string
	 * with no RepNotify:
	 *   CoreVersion  the host's core version; a client with another version ignores the actor
	 * set only through <Core>_PresenceSetVersion(CoreVersion). One reliable server event:
	 *   <Core>_SV_Report(Report)  its body checks Len(Report) before any Lua copies it: over 8192 characters it calls
	 *                             <Core>_PresenceIn("", Len), otherwise <Core>_PresenceIn(Report, Len)
	 * <Core>_PresenceIn(Report, Len) has an empty body: core's Lua post-hooks it on the host. The shape proven in B3/B4.
	 * Public under story 18's add-only rule: names and the property list never change once released.
	 */
	UBlueprint* BuildPresence(const FString& Dir, const FString& Core)
	{
		UBlueprint* BP = NewBlueprint(Dir / (Core + TEXT("Presence")), AActor::StaticClass(), UBlueprint::StaticClass(), UBlueprintGeneratedClass::StaticClass());
		const FName Version = TEXT("CoreVersion");
		const FName Report = TEXT("Report");
		const FName LenPin = TEXT("Len");
		const FName InFn = FName(Core + TEXT("_PresenceIn"));
		const FName EventName = FName(Core + TEXT("_SV_Report"));
		const int32 MaxReport = 8192;
		checkf(!AActor::StaticClass()->FindPropertyByName(Version), TEXT("AActor already has a property %s"), *Version.ToString());
		FBlueprintEditorUtils::AddMemberVariable(BP, Version, StrT(), TEXT(""));
		SetVarNet(BP, Version);
		FFunc SetVersion = AddStringSetter(BP, Core, TEXT("PresenceSetVersion"), Version);
		AddFunction(BP, InFn, {{Report, StrT()}, {LenPin, IntT()}}, {}); // empty body: Lua post-hooks it
		if (!Compile(BP)) return nullptr;
		FillStringSetter(BP, SetVersion, Version);

		UEdGraph* EG = FBlueprintEditorUtils::FindEventGraph(BP);
		ClearGraph(BP, EG);
		{
			FGraph G(BP, EG);
			UK2Node_CustomEvent* E = G.Custom(EventName, FUNC_Net | FUNC_NetReliable | FUNC_NetServer, Report);
			UK2Node_CallFunction* Len = G.Call(UKismetStringLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetStringLibrary, Len));
			G.Link(E, Report, Len, TEXT("S"));
			UK2Node_CallFunction* Over = G.Call(UKismetMathLibrary::StaticClass(), GET_FUNCTION_NAME_CHECKED(UKismetMathLibrary, Greater_IntInt));
			G.Link(Len, PN_Ret, Over, TEXT("A"));
			G.Default(Over, TEXT("B"), FString::FromInt(MaxReport));
			UK2Node_IfThenElse* If = G.Branch();
			G.Link(Over, PN_Ret, If, UEdGraphSchema_K2::PN_Condition);
			// over the cap: the length only, never the text
			UK2Node_CallFunction* InEmpty = G.CallSelf(InFn);
			G.Default(InEmpty, Report, TEXT(""));
			G.Link(Len, PN_Ret, InEmpty, LenPin);
			// within the cap: the text and its length
			UK2Node_CallFunction* InFull = G.CallSelf(InFn);
			G.Link(E, Report, InFull, Report);
			G.Link(Len, PN_Ret, InFull, LenPin);
			G.Link(E, PN_Then, If, PN_Exec);
			G.Link(If, UEdGraphSchema_K2::PN_Then, InEmpty, PN_Exec);
			G.Link(If, UEdGraphSchema_K2::PN_Else, InFull, PN_Exec);
		}
		if (!Compile(BP)) return nullptr;

		AActor* CDO = CastChecked<AActor>(BP->GeneratedClass->GetDefaultObject());
		// The CDO isn't initialized, so set bReplicates through its property (SetReplicates warns on pre-init actors).
		FBoolProperty* RepProp = FindFProperty<FBoolProperty>(AActor::StaticClass(), TEXT("bReplicates"));
		check(RepProp);
		RepProp->SetPropertyValue_InContainer(CDO, true);
		CDO->bAlwaysRelevant = true;
		UE_LOG(LogCoreGen, Display, TEXT("NET %sPresence CDO: bReplicates=%d bAlwaysRelevant=%d"), *Core, CDO->GetIsReplicated() ? 1 : 0, CDO->bAlwaysRelevant ? 1 : 0);
		int32 NetProps = 0;
		for (TFieldIterator<FProperty> It(BP->GeneratedClass, EFieldIteratorFlags::ExcludeSuper); It; ++It)
		{
			const bool bNet = It->HasAnyPropertyFlags(CPF_Net);
			NetProps += bNet ? 1 : 0;
			UE_LOG(LogCoreGen, Display, TEXT("NET %sPresence property %s net=%d repnotify=%s"), *Core, *It->GetName(), bNet ? 1 : 0, *It->RepNotifyFunc.ToString());
		}
		const EFunctionFlags Want = FUNC_Net | FUNC_NetReliable | FUNC_NetServer;
		UFunction* Ev = BP->GeneratedClass->FindFunctionByName(EventName);
		UFunction* In = BP->GeneratedClass->FindFunctionByName(InFn);
		const uint32 EvFlags = Ev ? static_cast<uint32>(Ev->FunctionFlags) : 0;
		UE_LOG(LogCoreGen, Display, TEXT("NET %sPresence event %s flags=0x%08X (want Net|NetReliable|NetServer 0x%08X); %s %s"),
			*Core, *EventName.ToString(), EvFlags, static_cast<uint32>(Want), *InFn.ToString(), In ? TEXT("present") : TEXT("MISSING"));
		if (!CDO->GetIsReplicated() || !CDO->bAlwaysRelevant || NetProps != 1 || !Ev || (Ev->FunctionFlags & Want) != Want
			|| Ev->HasAnyFunctionFlags(FUNC_NetMulticast | FUNC_NetClient) || !In || In->HasAnyFunctionFlags(FUNC_Net))
		{
			UE_LOG(LogCoreGen, Error, TEXT("NET %sPresence is not set up as intended (replicated=%d alwaysRelevant=%d net properties=%d event flags=0x%08X %s=%s; want 1 1 1, a reliable server event, a local function)"),
				*Core, CDO->GetIsReplicated() ? 1 : 0, CDO->bAlwaysRelevant ? 1 : 0, NetProps, EvFlags, *InFn.ToString(), In ? TEXT("present") : TEXT("missing"));
			return nullptr;
		}
		if (!Save(BP)) return nullptr;
		return BP;
	}

	// ---------------------------------------------------------------- the map markers (map service story 4)
	//
	// Public API under story 18's add-only rule: the class names, the settings (names, types) and the component layout
	// below never change once released. Cooked levels are unversioned and store a placed marker's properties by their
	// position in the class's property list, so an author's level cooked against these classes must load against
	// exactly the same layout (docs/custom-maps.md, stage 2). New settings or Item values are only ever appended.

	/** The preview slots every kind carries, in this order after DefaultSceneRoot. Never reorder, rename or resize. */
	constexpr int32 NumStaticSlots = 8;
	constexpr int32 NumSkeletalSlots = 2;
	const TCHAR* BoxMeshPath = TEXT("/Engine/BasicShapes/Cube.Cube");
	const TCHAR* BoxMaterialPath = TEXT("/Engine/BasicShapes/BasicShapeMaterial.BasicShapeMaterial");
	/**
	 * Core story 52: Inside's box is a room, so it is see-through. An engine material whose blend mode is Translucent and
	 * that renders without parameters (its one vector parameter, Color, has a default). Editor-only like every slot: the
	 * cook strips it, so it is never shipped.
	 */
	const TCHAR* TranslucentBoxMaterialPath = TEXT("/Engine/EngineDebugMaterials/M_SimpleTranslucent.M_SimpleTranslucent");

	/**
	 * The twenty-one kinds, in build order: /Game/Mods/<Core>/Map/BP_Marker_<Kind>. The golden layout lists them in this order.
	 * Add-only: core story 51 appended ClassifiedLever, Door and ShowcaseHelicopter after Sky; core story 52 Inside; core
	 * story 54 Snowmobile, Snowcat and FuelPump; map service story 21 Scanner; map service story 22 Lights and Doors on Generator; map service story 20 OneWay on Door (default false: it opens only from the side its leaf doesn't swing into). Core story 56 appended settings to Start (the lever pick rule) and Lever (Group). Map service story 27 appended Weather.
	 */
	const TCHAR* const MarkerKinds[] = { TEXT("Start"), TEXT("Item"), TEXT("Intel"), TEXT("Computer"), TEXT("Generator"), TEXT("Lever"),
		TEXT("EnemySpawner"), TEXT("EnemyWaypoint"), TEXT("Landing"), TEXT("Map"), TEXT("Location"), TEXT("Sky"),
		TEXT("ClassifiedLever"), TEXT("Door"), TEXT("ShowcaseHelicopter"), TEXT("Inside"),
		TEXT("Snowmobile"), TEXT("Snowcat"), TEXT("FuelPump"), TEXT("Scanner"), TEXT("Weather") };

	/** E_MarkerItem's values, in order (the byte value is the index). Only ever appended; the map service maps each to the game's item class. */
	const TCHAR* const MarkerItems[] = { TEXT("Painkillers"), TEXT("Flashlight"), TEXT("GasCan") };

	FEdGraphPinType ArrayOf(FEdGraphPinType T)
	{
		T.ContainerType = EPinContainerType::Array;
		return T;
	}

	/** /Game/Mods/<Core>/Map/E_MarkerItem: the Item marker's dropdown. */
	UUserDefinedEnum* BuildItemEnum(const FString& MapDir)
	{
		const FString LongName = MapDir / TEXT("E_MarkerItem");
		UPackage* Pkg = CreatePackage(*LongName);
		Pkg->FullyLoad();
		UUserDefinedEnum* Enum = CastChecked<UUserDefinedEnum>(FEnumEditorUtils::CreateUserDefinedEnum(Pkg, FName(FPackageName::GetShortName(LongName)), RF_Public | RF_Standalone | RF_Transactional));
		for (int32 I = 0; I < UE_ARRAY_COUNT(MarkerItems); ++I)
		{
			FEnumEditorUtils::AddNewEnumeratorForUserDefinedEnum(Enum);
			if (!FEnumEditorUtils::SetEnumeratorDisplayName(Enum, I, FText::FromString(MarkerItems[I])))
			{
				UE_LOG(LogCoreGen, Error, TEXT("E_MarkerItem: could not name value %d %s"), I, MarkerItems[I]);
				return nullptr;
			}
		}
		// The enum's own count entry (_MAX) follows the values; anything else means a value was added twice or lost.
		if (Enum->NumEnums() != UE_ARRAY_COUNT(MarkerItems) + 1)
		{
			UE_LOG(LogCoreGen, Error, TEXT("E_MarkerItem has %d entries, want %d values and _MAX"), Enum->NumEnums(), int32(UE_ARRAY_COUNT(MarkerItems)));
			return nullptr;
		}
		FString Values;
		for (int32 I = 0; I < UE_ARRAY_COUNT(MarkerItems); ++I)
		{
			// Frozen (story 4): the editor's own internal names NewEnumerator<N>, value N. Uncooked levels store the
			// value by its internal name, cooked ones by its number; both must stay.
			const FString Internal = Enum->GetNameStringByIndex(I);
			if (Internal != FString::Printf(TEXT("NewEnumerator%d"), I) || Enum->GetValueByIndex(I) != I)
			{
				UE_LOG(LogCoreGen, Error, TEXT("E_MarkerItem value %d is %s=%lld, want NewEnumerator%d=%d"), I, *Internal, Enum->GetValueByIndex(I), I, I);
				return nullptr;
			}
			Values += FString::Printf(TEXT("%s%d=%s"), I ? TEXT(", ") : TEXT(""), int32(Enum->GetValueByIndex(I)), *Enum->GetDisplayNameTextByIndex(I).ToString());
		}
		UE_LOG(LogCoreGen, Display, TEXT("MARKER enum %s values: %s"), *LongName, *Values);
		return Save(Enum) ? Enum : nullptr;
	}

	struct FMarkerVar
	{
		const TCHAR* Name;
		FEdGraphPinType Type;
		/** Set in the level by the author (instance-editable). False: runtime-only (not editable, transient). */
		bool bEditable = true;
		double Min = 0, Max = 0; // ClampMin/ClampMax when Min < Max
		/** A boolean setting whose class default is true (set on the CDO after compile, so the golden layout shows it). */
		bool bDefaultTrue = false;
		/** Core story 54: a real setting's class default (set on the CDO after compile, so the golden layout shows it); 0 leaves it. */
		double DefaultReal = 0;
	};

	struct FMarkerKind
	{
		const TCHAR* Kind;
		/** The class has a visible mesh: Preview_S0 shows a box of this size (uu, its base at the marker). Zero: no box. */
		FVector Box = FVector::ZeroVector;
		/** The sprite (an engine editor texture) of the editor-only billboard Icon every kind has. */
		const TCHAR* Icon = nullptr;
		TArray<FMarkerVar> Vars;
		bool bBeginPlay = false;
		/** Preview_S0's material; null: BoxMaterialPath (core story 52: Inside's is translucent). */
		const TCHAR* BoxMaterial = nullptr;
	};

	/** No collision, no navigation effect, no shadow, editor-only: the cook strips it, so no cooked marker names its mesh. */
	void PreviewOnly(UPrimitiveComponent* C)
	{
		C->bIsEditorOnly = true;
		C->SetCollisionProfileName(UCollisionProfile::NoCollision_ProfileName);
		C->SetCollisionEnabled(ECollisionEnabled::NoCollision);
		C->SetGenerateOverlapEvents(false);
		C->SetCanEverAffectNavigation(false);
		C->SetCastShadow(false);
		C->bCastDynamicShadow = false;
		C->bCastStaticShadow = false;
	}

	USCS_Node* AddComponent(UBlueprint* BP, USCS_Node* Parent, UClass* Class, const FString& Name)
	{
		USCS_Node* N = BP->SimpleConstructionScript->CreateNode(Class, FName(*Name));
		Parent->AddChildNode(N);
		return N;
	}

	/** The SCS's DefaultSceneRoot (CreateBlueprint makes it; reuse it, never add a second one). */
	USCS_Node* SceneRoot(UBlueprint* BP)
	{
		USimpleConstructionScript* SCS = BP->SimpleConstructionScript;
		SCS->ValidateSceneRootNodes();
		if (USCS_Node* Def = SCS->GetDefaultSceneRootNode())
		{
			if (!SCS->GetRootNodes().Contains(Def)) SCS->AddNode(Def);
			return Def;
		}
		USCS_Node* N = SCS->CreateNode(USceneComponent::StaticClass(), USceneComponent::GetDefaultSceneRootVariableName());
		SCS->AddNode(N);
		return N;
	}

	/**
	 * /Game/Mods/<Core>/Map/BP_Marker_<Kind>: an Actor with DefaultSceneRoot, then Preview_S0..S7 (StaticMeshComponent) and
	 * Preview_K0..K1 (SkeletalMeshComponent), all editor-only and empty except Preview_S0's box on kinds with a visible
	 * mesh, then an editor-only billboard Icon (every kind, so all nineteen share one component list). Then the kind's
	 * instance-editable settings. No logic: only Start has an (empty) enabled ReceiveBeginPlay, which the map service hooks.
	 */
	UBlueprint* BuildMarker(const FString& MapDir, const FMarkerKind& K)
	{
		const FString Name = FString::Printf(TEXT("BP_Marker_%s"), K.Kind);
		UBlueprint* BP = NewBlueprint(MapDir / Name, AActor::StaticClass(), UBlueprint::StaticClass(), UBlueprintGeneratedClass::StaticClass());
		USCS_Node* Root = SceneRoot(BP);
		for (int32 I = 0; I < NumStaticSlots; ++I)
		{
			USCS_Node* N = AddComponent(BP, Root, UStaticMeshComponent::StaticClass(), FString::Printf(TEXT("Preview_S%d"), I));
			UStaticMeshComponent* C = CastChecked<UStaticMeshComponent>(N->ComponentTemplate);
			PreviewOnly(C);
			if (I == 0 && !K.Box.IsZero())
			{
				UStaticMesh* Box = LoadObject<UStaticMesh>(nullptr, BoxMeshPath);
				const TCHAR* MatPath = K.BoxMaterial ? K.BoxMaterial : BoxMaterialPath;
				UMaterialInterface* Mat = LoadObject<UMaterialInterface>(nullptr, MatPath);
				checkf(Box && Mat, TEXT("Engine basic shapes or box material missing (%s, %s)"), BoxMeshPath, MatPath);
				if (K.BoxMaterial) checkf(Mat->GetBlendMode() == BLEND_Translucent, TEXT("%s is not translucent"), MatPath);
				C->SetStaticMesh(Box);
				C->SetMaterial(0, Mat);
				// The cube is 100 uu, centred: scale it to the box and rest it on the marker's origin.
				C->SetRelativeScale3D(K.Box / 100.0);
				C->SetRelativeLocation(FVector(0, 0, K.Box.Z / 2));
			}
		}
		for (int32 I = 0; I < NumSkeletalSlots; ++I)
		{
			USCS_Node* N = AddComponent(BP, Root, USkeletalMeshComponent::StaticClass(), FString::Printf(TEXT("Preview_K%d"), I));
			PreviewOnly(CastChecked<USkeletalMeshComponent>(N->ComponentTemplate));
		}
		{
			USCS_Node* N = AddComponent(BP, Root, UBillboardComponent::StaticClass(), TEXT("Icon"));
			UBillboardComponent* C = CastChecked<UBillboardComponent>(N->ComponentTemplate);
			UTexture2D* Sprite = LoadObject<UTexture2D>(nullptr, K.Icon);
			checkf(Sprite, TEXT("No editor sprite %s"), K.Icon);
			C->SetSprite(Sprite);
			C->bIsEditorOnly = true;
			C->SetHiddenInGame(true);
		}
		for (const FMarkerVar& V : K.Vars)
		{
			FBlueprintEditorUtils::AddMemberVariable(BP, FName(V.Name), V.Type);
			FBlueprintEditorUtils::SetBlueprintOnlyEditableFlag(BP, FName(V.Name), !V.bEditable);
			if (!V.bEditable) FBlueprintEditorUtils::SetVariableTransientFlag(BP, FName(V.Name), true);
			if (V.Min < V.Max)
			{
				for (const TCHAR* Key : { TEXT("ClampMin"), TEXT("UIMin") }) FBlueprintEditorUtils::SetBlueprintVariableMetaData(BP, FName(V.Name), nullptr, Key, FString::SanitizeFloat(V.Min));
				for (const TCHAR* Key : { TEXT("ClampMax"), TEXT("UIMax") }) FBlueprintEditorUtils::SetBlueprintVariableMetaData(BP, FName(V.Name), nullptr, Key, FString::SanitizeFloat(V.Max));
			}
		}
		UEdGraph* EG = FBlueprintEditorUtils::FindEventGraph(BP);
		ClearGraph(BP, EG);
		if (K.bBeginPlay)
		{
			int32 Y = 0;
			UK2Node_Event* Begin = FKismetEditorUtilities::AddDefaultEventNode(BP, EG, TEXT("ReceiveBeginPlay"), AActor::StaticClass(), Y);
			if (!Begin) { UE_LOG(LogCoreGen, Error, TEXT("%s: no BeginPlay event node"), *Name); return nullptr; }
			Begin->SetEnabledState(ENodeEnabledState::Enabled, false);
		}
		if (!Compile(BP)) return nullptr;
		UClass* C = BP->GeneratedClass;
		// Core story 52: boolean defaults on the class default object (the CDO isn't initialized, so through the property,
		// as for NetCore's bReplicates). An unset placed marker then reads true.
		for (const FMarkerVar& V : K.Vars)
		{
			if (!V.bDefaultTrue) continue;
			FBoolProperty* P = FindFProperty<FBoolProperty>(C, FName(V.Name));
			checkf(P, TEXT("%s: %s is not a boolean"), *Name, V.Name);
			P->SetPropertyValue_InContainer(C->GetDefaultObject(), true);
			UE_LOG(LogCoreGen, Display, TEXT("MARKER %s default %s=%d"), *Name, V.Name, P->GetPropertyValue_InContainer(C->GetDefaultObject()) ? 1 : 0);
		}
		// Core story 54: real defaults the same way (a placed vehicle marker reads Fuel 100 until the author changes it).
		for (const FMarkerVar& V : K.Vars)
		{
			if (V.DefaultReal == 0) continue;
			FDoubleProperty* P = FindFProperty<FDoubleProperty>(C, FName(V.Name));
			checkf(P, TEXT("%s: %s is not a real"), *Name, V.Name);
			P->SetPropertyValue_InContainer(C->GetDefaultObject(), V.DefaultReal);
			UE_LOG(LogCoreGen, Display, TEXT("MARKER %s default %s=%f"), *Name, V.Name, P->GetPropertyValue_InContainer(C->GetDefaultObject()));
		}
		const bool bOwnBegin = C->FindFunctionByName(TEXT("ReceiveBeginPlay"), EIncludeSuperFlag::ExcludeSuper) != nullptr;
		if (bOwnBegin != K.bBeginPlay)
		{
			UE_LOG(LogCoreGen, Error, TEXT("%s: own ReceiveBeginPlay=%d, want %d"), *Name, bOwnBegin, K.bBeginPlay);
			return nullptr;
		}
		// The frozen layout, logged so a change shows up in the build log; -Layout= writes it for build.ps1's comparison.
		FString Order;
		for (TFieldIterator<FProperty> It(C, EFieldIteratorFlags::ExcludeSuper); It; ++It) Order += (Order.IsEmpty() ? TEXT("") : TEXT(", ")) + It->GetName();
		FString Comps;
		for (USCS_Node* N : BP->SimpleConstructionScript->GetAllNodes()) Comps += (Comps.IsEmpty() ? TEXT("") : TEXT(", ")) + N->GetVariableName().ToString();
		UE_LOG(LogCoreGen, Display, TEXT("MARKER %s components: %s"), *Name, *Comps);
		UE_LOG(LogCoreGen, Display, TEXT("MARKER %s members: %s"), *Name, *Order);
		return Save(BP) ? BP : nullptr;
	}

	/** The nineteen markers and E_MarkerItem under /Game/Mods/<Core>/Map/ (the settings' types follow the demo's BP_DM_*Marker). */
	bool BuildMarkers(const FString& Dir)
	{
		const FString MapDir = Dir / TEXT("Map");
		UUserDefinedEnum* Items = BuildItemEnum(MapDir);
		if (!Items) return false;
		const FEdGraphPinType Str = StrT();
		const FEdGraphPinType Actor = ObjT(AActor::StaticClass());
		const FEdGraphPinType Vec = PinType(UEdGraphSchema_K2::PC_Struct, TBaseStructure<FVector>::Get());
		const TArray<FMarkerKind> Kinds = {
			// GameStartService_C; the map service hooks this class's ReceiveBeginPlay. Core story 56: the level's satellite lever
			// pick rule, read by the host once per match: it keeps LeversMin..LeversMax of the Lever markers (at least 1), at
			// least LeverGroupMin of every named Group. Off while LeversMax is 0 (every lever spawns).
			{ TEXT("Start"), FVector::ZeroVector, TEXT("/Engine/EditorResources/S_Player.S_Player"),
				{ { TEXT("LeversMin"), IntT(), true, 0.0, 64.0 }, { TEXT("LeversMax"), IntT(), true, 0.0, 64.0 }, { TEXT("LeverGroupMin"), IntT(), true, 0.0, 64.0 } }, true },
			// An item lying on the floor. ItemName (appended) is the game item's catalogue name; the old Item dropdown is dead (only 0 is accepted).
			{ TEXT("Item"), FVector(30, 30, 30), TEXT("/Engine/EditorResources/S_Actor.S_Actor"), { { TEXT("Item"), PinType(UEdGraphSchema_K2::PC_Byte, Items) }, { TEXT("ItemName"), Str } } },
			// One classified intel; markers with the same AreaName make one area. TaskText: the Journal's task text.
			{ TEXT("Intel"), FVector(50, 40, 10), TEXT("/Engine/EditorResources/S_Actor.S_Actor"), { { TEXT("AreaName"), Str }, { TEXT("UniqueIdentifier"), Str }, { TEXT("TaskText"), Str } } },
			// The nuke computer: Landing is the Landing marker the evac flies to; ReinforcementStart a PlayerStart.
			{ TEXT("Computer"), FVector(40, 40, 30), TEXT("/Engine/EditorResources/S_Actor.S_Actor"), { { TEXT("LocationName"), Str }, { TEXT("Landing"), Actor }, { TEXT("ReinforcementStart"), ObjT(APlayerStart::StaticClass()) } } },
			// A generator; Equipment lists the markers it powers.
			{ TEXT("Generator"), FVector(150, 100, 120), TEXT("/Engine/EditorResources/S_Actor.S_Actor"), { { TEXT("LocationName"), Str }, { TEXT("Equipment"), ArrayOf(Actor) }, { TEXT("Lights"), ArrayOf(Actor) }, { TEXT("Doors"), ArrayOf(Actor) } } },
			// A satellite lever (Lever_Actor_C). Core story 56: Group names its group for the Start marker's pick rule (empty: no
			// group, no minimum).
			{ TEXT("Lever"), FVector(20, 20, 120), TEXT("/Engine/EditorResources/S_Trigger.S_Trigger"), { { TEXT("Group"), Str } } },
			{ TEXT("EnemySpawner"), FVector::ZeroVector, TEXT("/Engine/EditorResources/S_Pawn.S_Pawn"), {} },
			{ TEXT("EnemyWaypoint"), FVector::ZeroVector, TEXT("/Engine/EditorResources/S_NavP.S_NavP"), {} },
			// The evac helicopter's start over this Landing (map service story 26), in metres: StartHeight above it (10..1000, default
			// 250) and StartDistance out from it (0..1000, default 50), the stock values; the map service checks the range again.
			{ TEXT("Landing"), FVector::ZeroVector, TEXT("/Engine/EditorResources/S_TargetPoint.S_TargetPoint"),
				{ { TEXT("StartHeight"), RealT(), true, 10.0, 1000.0, false, 250.0 }, { TEXT("StartDistance"), RealT(), true, 0.0, 1000.0, false, 50.0 } } },
			// The Journal map: Picture (an object path in the map's own pak), its world rectangle; KeepPicture is runtime-only.
			{ TEXT("Map"), FVector::ZeroVector, TEXT("/Engine/EditorResources/S_Note.S_Note"),
				{ { TEXT("Picture"), Str }, { TEXT("RectMin"), Vec }, { TEXT("RectMax"), Vec }, { TEXT("KeepPicture"), ObjT(UTexture2D::StaticClass()), false } } },
			// One area flag on the Journal map.
			{ TEXT("Location"), FVector::ZeroVector, TEXT("/Engine/EditorResources/S_TextRenderActorIcon.S_TextRenderActorIcon"), { { TEXT("LocationName"), Str } } },
			// The sky: StartHour 0..24, the time of day the match starts at.
			{ TEXT("Sky"), FVector::ZeroVector, TEXT("/Engine/EditorResources/S_SkyAtmosphere.S_SkyAtmosphere"), { { TEXT("StartHour"), RealT(), true, 0.0, 24.0 } } },
			// Core story 51. One lever of a classified group (Lever_Classified_C): levers with the same UniqueIdentifier are one
			// group and one task of their AreaName's objective (the task text is the first non-empty TaskText of the group's levers by name, else derived from the id).
			{ TEXT("ClassifiedLever"), FVector(20, 30, 60), TEXT("/Engine/EditorResources/S_TriggerBox.S_TriggerBox"), { { TEXT("AreaName"), Str }, { TEXT("UniqueIdentifier"), Str }, { TEXT("TaskText"), Str } } },
			// An unlocked office door (DoorOffice_C).
			{ TEXT("Door"), FVector(100, 10, 210), TEXT("/Engine/EditorResources/S_KHinge.S_KHinge"), { { TEXT("OneWay"), BoolT() } } },
			// The parked helicopter the game pans the camera to at the match start (Helicopter_BP_Showcase_Landing_C); invisible
			// until then, so an icon kind.
			{ TEXT("ShowcaseHelicopter"), FVector::ZeroVector, TEXT("/Engine/EditorResources/S_SceneCaptureIcon.S_SceneCaptureIcon"), {} },
			// Core story 52. An indoor volume (BP_Inside_C): the box is a 100 uu cube resting on the marker, sized by the actor's
			// scale (Scale X/Y/Z = the room in metres). Heated (default true) is the game's NoHeater inverted.
			{ TEXT("Inside"), FVector(100, 100, 100), TEXT("/Engine/EditorResources/S_Emitter.S_Emitter"), { { TEXT("Heated"), BoolT(), true, 0.0, 0.0, true } }, false,
				TranslucentBoxMaterialPath },
			// Core story 54. The game's vehicles, one kind per class so each marker previews its real vehicle. Fuel is the
			// starting fuel on the game's 0..100 scale (default 100); InfiniteFuel keeps it full (for testing). The host spawns
			// them 100 uu up with the marker's yaw only.
			{ TEXT("Snowmobile"), FVector(300, 120, 120), TEXT("/Engine/EditorResources/S_Thruster.S_Thruster"),
				{ { TEXT("Fuel"), RealT(), true, 0.0, 100.0, false, 100.0 }, { TEXT("InfiniteFuel"), BoolT() } } },
			{ TEXT("Snowcat"), FVector(600, 300, 280), TEXT("/Engine/EditorResources/S_KPrismatic.S_KPrismatic"),
				{ { TEXT("Fuel"), RealT(), true, 0.0, 100.0, false, 100.0 }, { TEXT("InfiniteFuel"), BoolT() } } },
			// The gas station pump (GasPump_Interactable_C); it refuels through the game's own menu. No settings.
			{ TEXT("FuelPump"), FVector(80, 60, 180), TEXT("/Engine/EditorResources/S_RadForce.S_RadForce"), {} },
			// Map service story 21. The game's hand scanner (bp_keypad_C); Door is the Door marker it opens (locked until a scan).
			{ TEXT("Scanner"), FVector(30, 20, 40), TEXT("/Engine/EditorResources/S_PortalActorIcon2.S_PortalActorIcon2"), { { TEXT("Door"), Actor } } },
			// Map service story 27. Optional, at most one per level: the fog, weather and sky the map service gives the sky it spawns
			// and the weather beside it. The defaults are Tower Island's (V8.3.7): Fog 5.8 (0..10), CloudCoverage 5 (0..10),
			// SnowDepth 27 (0..100), RandomWeather true, Season 2.857 (0..4, mid winter), TimeSpeed 1.5 (0..10). A new class,
			// so levels cooked before it keep loading; the map service checks every range again.
			{ TEXT("Weather"), FVector::ZeroVector, TEXT("/Engine/EditorResources/S_ExpoHeightFog.S_ExpoHeightFog"),
				{ { TEXT("Fog"), RealT(), true, 0.0, 10.0, false, 5.8 }, { TEXT("CloudCoverage"), RealT(), true, 0.0, 10.0, false, 5.0 },
				  { TEXT("SnowDepth"), RealT(), true, 0.0, 100.0, false, 27.0 }, { TEXT("RandomWeather"), BoolT(), true, 0.0, 0.0, true },
				  { TEXT("Season"), RealT(), true, 0.0, 4.0, false, 2.857 }, { TEXT("TimeSpeed"), RealT(), true, 0.0, 10.0, false, 1.5 } } },
		};
		check(Kinds.Num() == UE_ARRAY_COUNT(MarkerKinds));
		for (int32 I = 0; I < Kinds.Num(); ++I)
		{
			check(FCString::Strcmp(Kinds[I].Kind, MarkerKinds[I]) == 0);
			if (!BuildMarker(MapDir, Kinds[I])) return false;
		}
		UE_LOG(LogCoreGen, Display, TEXT("MARKER %d markers and E_MarkerItem under %s"), Kinds.Num(), *MapDir);
		return true;
	}

	/** A property's type for the layout: its kind, and the class, struct or enum it names (the core folder as <Core>). */
	FString LayoutType(const FProperty* P, const FString& Dir)
	{
		FString T;
		if (const FArrayProperty* A = CastField<FArrayProperty>(P)) T = TEXT("array<") + LayoutType(A->Inner, Dir) + TEXT(">");
		else if (const FObjectPropertyBase* O = CastField<FObjectPropertyBase>(P)) T = P->GetClass()->GetName() + TEXT("<") + (O->PropertyClass ? O->PropertyClass->GetPathName() : FString(TEXT("?"))) + TEXT(">");
		else if (const FStructProperty* S = CastField<FStructProperty>(P)) T = TEXT("StructProperty<") + S->Struct->GetPathName() + TEXT(">");
		else if (const FByteProperty* B = CastField<FByteProperty>(P)) T = B->Enum ? TEXT("ByteProperty<") + B->Enum->GetPathName() + TEXT(">") : FString(TEXT("ByteProperty"));
		else if (const FEnumProperty* E = CastField<FEnumProperty>(P)) T = TEXT("EnumProperty<") + E->GetEnum()->GetPathName() + TEXT(">");
		else T = P->GetClass()->GetName();
		return T.Replace(*(Dir + TEXT("/")), TEXT("/Game/Mods/<Core>/"), ESearchCase::CaseSensitive);
	}

	/**
	 * The frozen layout of /Game/Mods/<Core>/Map/ as loaded (from memory after a generate, or from disk with -LayoutOnly):
	 * per marker its components in SCS order (name, class, parent, editor-only), its own properties in the class's
	 * property order (which is the order a cooked, unversioned level stores a placed marker's values in), with their
	 * types and flags, and its own functions; then E_MarkerItem's entries (index, internal name, value, display name).
	 * build.ps1 compares these lines with the committed golden file (unreal/map-markers.layout).
	 */
	bool DescribeMarkers(const FString& Dir, TArray<FString>& Out)
	{
		const FString MapDir = Dir / TEXT("Map");
		for (const TCHAR* Kind : MarkerKinds)
		{
			const FString Name = FString::Printf(TEXT("BP_Marker_%s"), Kind);
			UBlueprint* BP = LoadObject<UBlueprint>(nullptr, *(MapDir / Name + TEXT(".") + Name));
			UClass* C = BP ? BP->GeneratedClass.Get() : nullptr;
			if (!C || !BP->SimpleConstructionScript)
			{
				UE_LOG(LogCoreGen, Error, TEXT("LAYOUT %s/%s did not load as a Blueprint class"), *MapDir, *Name);
				return false;
			}
			Out.Add(FString::Printf(TEXT("%s parent %s"), *Name, *BP->ParentClass->GetPathName()));
			int32 I = 0;
			for (USCS_Node* N : BP->SimpleConstructionScript->GetAllNodes())
			{
				FName ParentName = NAME_None;
				for (USCS_Node* P : BP->SimpleConstructionScript->GetAllNodes()) if (P->GetChildNodes().Contains(N)) ParentName = P->GetVariableName();
				const UActorComponent* T = N->ComponentTemplate;
				// The template's settings the spec fixes: collision, navigation, shadow, the box mesh, the icon's sprite.
				FString Extra;
				if (const UPrimitiveComponent* Prim = Cast<UPrimitiveComponent>(T))
				{
					Extra += FString::Printf(TEXT(" collision=%s nav=%d shadow=%d"), *UEnum::GetValueAsString(Prim->GetCollisionEnabled()),
						Prim->CanEverAffectNavigation() ? 1 : 0, Prim->CastShadow ? 1 : 0);
				}
				if (const UStaticMeshComponent* SM = Cast<UStaticMeshComponent>(T))
				{
					Extra += FString::Printf(TEXT(" mesh=%s"), SM->GetStaticMesh() ? *SM->GetStaticMesh()->GetPathName() : TEXT("None"));
				}
				if (const UBillboardComponent* BB = Cast<UBillboardComponent>(T))
				{
					Extra += FString::Printf(TEXT(" sprite=%s"), BB->Sprite ? *BB->Sprite->GetPathName() : TEXT("None"));
				}
				Out.Add(FString::Printf(TEXT("%s component %d %s %s parent=%s editoronly=%d%s"), *Name, I++, *N->GetVariableName().ToString(),
					N->ComponentClass ? *N->ComponentClass->GetName() : TEXT("?"), *ParentName.ToString(), T && T->bIsEditorOnly ? 1 : 0, *Extra));
			}
			I = 0;
			for (TFieldIterator<FProperty> It(C, EFieldIteratorFlags::ExcludeSuper); It; ++It)
			{
				const bool bEdit = It->HasAnyPropertyFlags(CPF_Edit) && !It->HasAnyPropertyFlags(CPF_DisableEditOnInstance);
				FString Extra;
				for (const TCHAR* Key : { TEXT("ClampMin"), TEXT("ClampMax") })
				{
					if (It->HasMetaData(Key)) Extra += FString::Printf(TEXT(" %s=%s"), Key, *It->GetMetaData(Key));
				}
				// The class default (exported text, the core folder as <Core>): what an unset placed marker reads.
				FString Default;
				It->ExportTextItem_InContainer(Default, C->GetDefaultObject(), nullptr, nullptr, PPF_None);
				Default.ReplaceInline(TEXT("\r"), TEXT(" "));
				Default.ReplaceInline(TEXT("\n"), TEXT(" "));
				Default.ReplaceInline(*(Dir + TEXT("/")), TEXT("/Game/Mods/<Core>/"), ESearchCase::CaseSensitive);
				Out.Add(FString::Printf(TEXT("%s member %d %s %s edit=%d transient=%d%s default=\"%s\""), *Name, I++, *It->GetName(), *LayoutType(*It, Dir),
					bEdit ? 1 : 0, It->HasAnyPropertyFlags(CPF_Transient) ? 1 : 0, *Extra, *Default));
			}
			TArray<FString> Fns;
			for (TFieldIterator<UFunction> It(C, EFieldIteratorFlags::ExcludeSuper); It; ++It) Fns.Add(It->GetName());
			Fns.Sort();
			for (const FString& F : Fns) Out.Add(FString::Printf(TEXT("%s function %s"), *Name, *F.Replace(*Name, TEXT("<Self>"), ESearchCase::CaseSensitive)));
		}
		UUserDefinedEnum* Enum = LoadObject<UUserDefinedEnum>(nullptr, *(MapDir / TEXT("E_MarkerItem.E_MarkerItem")));
		if (!Enum)
		{
			UE_LOG(LogCoreGen, Error, TEXT("LAYOUT %s/E_MarkerItem did not load"), *MapDir);
			return false;
		}
		for (int32 I = 0; I < Enum->NumEnums(); ++I)
		{
			Out.Add(FString::Printf(TEXT("E_MarkerItem entry %d %s %lld \"%s\""), I, *Enum->GetNameStringByIndex(I), Enum->GetValueByIndex(I),
				I < Enum->NumEnums() - 1 ? *Enum->GetDisplayNameTextByIndex(I).ToString() : TEXT("-")));
		}
		return true;
	}

	/** -Layout=<file>: the layout lines (DescribeMarkers), one per line. */
	bool WriteLayout(const FString& Dir, const FString& File)
	{
		TArray<FString> Lines;
		if (!DescribeMarkers(Dir, Lines)) return false;
		if (!FFileHelper::SaveStringArrayToFile(Lines, *File))
		{
			UE_LOG(LogCoreGen, Error, TEXT("LAYOUT could not write %s"), *File);
			return false;
		}
		UE_LOG(LogCoreGen, Display, TEXT("LAYOUT %d lines for %s/Map -> %s"), Lines.Num(), *Dir, *File);
		return true;
	}
}

/**
 * UI design system story 10: core's own CommonUI style classes for the game's menu buttons (UI_Button_Master_C) in the
 * Polar Night look, under /Game/Mods/<Core>/UI/MenuButton/. Per slot F (Primary, Secondary, Tab: the game's
 * BP_NNRemasterMenu<F> each mirrors):
 *   BP_<Core>MenuText_F_{Normal,Active,Disabled}  UCommonTextStyle; no drop shadow
 *   BP_<Core>MenuStyle_F and BP_<Core>MenuStyle_F_Focus  UCommonButtonStyle; every brush (the single-material one too) a
 *       RoundedBox with no resource and outline radius 0, bSingleMaterial false; text styles: normal Normal (the Focus
 *       variant: Active), normal hovered, selected and selected hovered Active, disabled Disabled
 * Only these defaults are baked. At runtime core's native <Core>_MenuStyle copies the game style's layout, sounds and font
 * into these default objects and writes the Polar Night colours (theme tokens), so nothing of the game's is cooked in and no
 * game default object is ever touched. Logs the 15 class paths (the native's allowlist); false on a failure.
 */
static bool BuildMenuStyles(const FString& Dir, const FString& Core)
{
	const FString Sub = Dir / TEXT("UI/MenuButton");
	TArray<FString> Paths;
	FSlateBrush Flat;
	Flat.DrawAs = ESlateBrushDrawType::RoundedBox;
	Flat.SetResourceObject(nullptr);
	Flat.OutlineSettings.CornerRadii = FVector4(0, 0, 0, 0);
	Flat.OutlineSettings.RoundingType = ESlateBrushRoundingType::FixedRadius;
	for (const TCHAR* F : {TEXT("Primary"), TEXT("Secondary"), TEXT("Tab")})
	{
		TMap<FString, UClass*> Texts;
		for (const TCHAR* S : {TEXT("Normal"), TEXT("Active"), TEXT("Disabled")})
		{
			const FString Name = FString::Printf(TEXT("BP_%sMenuText_%s_%s"), *Core, F, S);
			UBlueprint* BP = NewBlueprint(Sub / Name, UCommonTextStyle::StaticClass(), UBlueprint::StaticClass(), UBlueprintGeneratedClass::StaticClass());
			if (!BP || !Compile(BP)) return false;
			UCommonTextStyle* CDO = CastChecked<UCommonTextStyle>(BP->GeneratedClass->GetDefaultObject());
			CDO->bUsesDropShadow = false;
			CDO->MarkPackageDirty();
			if (!Save(BP)) return false;
			Texts.Add(S, BP->GeneratedClass);
			Paths.Add(BP->GeneratedClass->GetPathName());
		}
		for (const bool bFocus : {false, true})
		{
			const FString Name = FString::Printf(TEXT("BP_%sMenuStyle_%s%s"), *Core, F, bFocus ? TEXT("_Focus") : TEXT(""));
			UBlueprint* BP = NewBlueprint(Sub / Name, UCommonButtonStyle::StaticClass(), UBlueprint::StaticClass(), UBlueprintGeneratedClass::StaticClass());
			if (!BP || !Compile(BP)) return false;
			UCommonButtonStyle* CDO = CastChecked<UCommonButtonStyle>(BP->GeneratedClass->GetDefaultObject());
			CDO->bSingleMaterial = false;
			for (FSlateBrush* B : {&CDO->SingleMaterialBrush, &CDO->NormalBase, &CDO->NormalHovered, &CDO->NormalPressed, &CDO->SelectedBase,
				&CDO->SelectedHovered, &CDO->SelectedPressed, &CDO->Disabled})
			{
				*B = Flat;
			}
			CDO->NormalTextStyle = bFocus ? Texts[TEXT("Active")] : Texts[TEXT("Normal")];
			CDO->NormalHoveredTextStyle = Texts[TEXT("Active")];
			CDO->SelectedTextStyle = Texts[TEXT("Active")];
			CDO->SelectedHoveredTextStyle = Texts[TEXT("Active")];
			CDO->DisabledTextStyle = Texts[TEXT("Disabled")];
			CDO->MarkPackageDirty();
			if (!Save(BP)) return false;
			Paths.Add(BP->GeneratedClass->GetPathName());
		}
	}
	for (const FString& P : Paths) UE_LOG(LogCoreGen, Display, TEXT("MENUSTYLE %s"), *P);
	if (Paths.Num() != 15)
	{
		UE_LOG(LogCoreGen, Error, TEXT("MENUSTYLE: %d classes generated, want 15"), Paths.Num());
		return false;
	}
	return true;
}

UCoreGenCommandlet::UCoreGenCommandlet()
{
	IsClient = false;
	IsServer = false;
	IsEditor = true;
	LogToConsole = true;
	ShowErrorCount = true;
}

/** UI design system story 2: logs which of its setters a generated widget has; false (with an error) when one is missing. */
static bool LogStory2Setters(UWidgetBlueprint* WBP, std::initializer_list<const TCHAR*> Names)
{
	if (!WBP) return false;
	FString Line;
	bool bAll = true;
	for (const TCHAR* N : Names)
	{
		const bool bHas = WBP->GeneratedClass->FindFunctionByName(N) != nullptr;
		bAll = bAll && bHas;
		Line += FString::Printf(TEXT(" %s=%s"), N, bHas ? TEXT("true") : TEXT("false"));
	}
	UE_LOG(LogCoreGen, Display, TEXT("SETTERS %s%s"), *WBP->GetName(), *Line);
	if (!bAll) UE_LOG(LogCoreGen, Error, TEXT("SETTERS: %s is missing a UI design system story 2 setter"), *WBP->GetName());
	return bAll;
}

int32 UCoreGenCommandlet::Main(const FString& Params)
{
	FString Core;
	if (!FParse::Value(*Params, TEXT("CoreName="), Core) || Core.IsEmpty())
	{
		UE_LOG(LogCoreGen, Error, TEXT("Pass -CoreName=<mod.json name>"));
		return 1;
	}
	const FString Dir = TEXT("/Game/Mods/") + Core;
	FString LayoutFile;
	FParse::Value(*Params, TEXT("Layout="), LayoutFile);
	// -LayoutOnly: write the layout of the markers already on disk (build.ps1 checks the author template's copies this way).
	if (FParse::Param(*Params, TEXT("LayoutOnly")))
	{
		if (LayoutFile.IsEmpty()) { UE_LOG(LogCoreGen, Error, TEXT("-LayoutOnly needs -Layout=<file>")); return 1; }
		return WriteLayout(Dir, LayoutFile) ? 0 : 1;
	}
	// Core story 24: the icons first (their own folder, Icons/), then the widgets; only WBP_<Core>Row references one of
	// them (core story 59: its marker dot, Icons/T_Dot).
	FString IconDir;
	FParse::Value(*Params, TEXT("IconDir="), IconDir);
	if (!BuildIcons(Dir, IconDir)) return 1;
	// Core story 55: the key-hint glyphs (their own folder, Glyphs/).
	FString GlyphDir;
	FParse::Value(*Params, TEXT("GlyphDir="), GlyphDir);
	if (!BuildGlyphs(Dir, GlyphDir)) return 1;
	if (!LogStory2Setters(BuildText(Dir, Core), {TEXT("SetBackgroundBox")})) return 1;
	if (!LogStory2Setters(BuildPanel(Dir, Core), {TEXT("SetBackgroundBox")})) return 1;
	// UI design system story 8: its flat state styles are checked and logged like story 2's setters
	if (!LogStory2Setters(BuildButton(Dir, Core), {TEXT("SetMaterialsBox"), TEXT("SetSounds"), TEXT("StyleFlat"), TEXT("CopyButtonStyle"),
		TEXT("LabelUsesForeground"), TEXT("SetLabelForeground"), TEXT("StyleCheckBox"), TEXT("CopyCheckBoxStyle")})) return 1;
	if (!LogStory2Setters(BuildList(Dir, Core), {TEXT("SetBackgroundBox"), TEXT("SetScrollLook")})) return 1;
	if (!LogStory2Setters(BuildRow(Dir, Core), {TEXT("SetBackgroundBox")})) return 1;
	if (!LogStory2Setters(BuildLift(Dir, Core), {TEXT("SetBackgroundBox")})) return 1; // core story 38: the lifted copy of a dragged row
	if (!LogStory2Setters(BuildScreen(Dir, Core), {TEXT("SetCardBox"), TEXT("SetCardSolid"), TEXT("SetPanelMode"), TEXT("SetTitleBlock"),
		TEXT("SetCardTop"), TEXT("SetTabBar"), TEXT("ScrollIntoView"), TEXT("SetScrollLook"), TEXT("SetCardFlat")})) return 1; // UI design system story 3: the panel; story 9: SetCardFlat
	if (!BuildImage(Dir, Core)) return 1;
	// Mod Manager story 4 (core 0.10.0): the choice and the slider (the checkbox is an icon-only button).
	if (!LogStory2Setters(BuildChoice(Dir, Core), {TEXT("SetBackgroundBox"), TEXT("SetArrowTextures"), TEXT("SetArrowGlyphs"), TEXT("SetEndMode"), TEXT("SetValuePadding"), TEXT("SetSounds")})) return 1;
	if (!LogStory2Setters(BuildSlider(Dir, Core), {TEXT("SetBackgroundBox")})) return 1;
	// Mod Manager v2 story 4 (core 0.25.0): the single-line text box.
	if (!LogStory2Setters(BuildTextbox(Dir, Core), {TEXT("SetBackgroundBox"), TEXT("SetUnderline"), TEXT("StyleBoxText"), TEXT("CopyBoxStyle"),
		TEXT("SetFrame")})) return 1;
	// Core story 55: one tab of a tab bar.
	if (!LogStory2Setters(BuildTab(Dir, Core), {TEXT("SetSounds")})) return 1;
	// Core story 59: the notice bar.
	if (!BuildNotice(Dir, Core)) return 1;
	// UI design system story 9: the drop-down and its options, the filter line, badges, progress, the spinner and the
	// nucleus tooltip; their setters logged like story 2's.
	if (!LogStory2Setters(BuildDropdown(Dir, Core), {TEXT("SetTag"), TEXT("SetSounds"), TEXT("StyleFlat"), TEXT("StyleBox"), TEXT("ViewportBox")})) return 1;
	if (!LogStory2Setters(BuildOption(Dir, Core), {TEXT("SetTag"), TEXT("SetSounds"), TEXT("StyleFlat"), TEXT("StyleBox"), TEXT("SetOutline")})) return 1;
	if (!LogStory2Setters(BuildFilterLine(Dir, Core), {TEXT("SetTag"), TEXT("SetPlates")})) return 1;
	if (!LogStory2Setters(BuildBadge(Dir, Core), {TEXT("SetTag"), TEXT("SetBadgeLook")})) return 1;
	if (!LogStory2Setters(BuildProgress(Dir, Core), {TEXT("SetTag"), TEXT("SetBarLook")})) return 1;
	if (!LogStory2Setters(BuildSpinner(Dir, Core), {TEXT("SetTag"), TEXT("SetThrobberLook")})) return 1;
	if (!LogStory2Setters(BuildTooltip(Dir, Core), {TEXT("SetTipLook")})) return 1;
	// UI design system story 10: the CommonUI style classes the game's menu buttons take under nucleus.
	if (!BuildMenuStyles(Dir, Core)) return 1;
	if (!BuildActor(Dir, Core)) return 1;
	// Core story 22 (core 0.11.0): the replicated host state, a class of its own (ModActor stays non-replicated).
	if (!BuildNet(Dir, Core)) return 1;
	// Core story 23 (core 0.12.0): the per-player presence actor with its reliable server RPC.
	if (!BuildPresence(Dir, Core)) return 1;
	if (!BuildMarkers(Dir)) return 1;
	if (!LayoutFile.IsEmpty() && !WriteLayout(Dir, LayoutFile)) return 1;
	UE_LOG(LogCoreGen, Display, TEXT("CoreGen: all assets for %s generated."), *Core);
	return 0;
}
