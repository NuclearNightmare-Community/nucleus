using UnrealBuildTool;

public class CoreGen : ModuleRules
{
	public CoreGen(ReadOnlyTargetRules Target) : base(Target)
	{
		PCHUsage = PCHUsageMode.UseExplicitOrSharedPCHs;
		PrivateDependencyModuleNames.AddRange(new[]
		{
			"Core", "CoreUObject", "Engine", "UnrealEd", "AssetRegistry",
			"BlueprintGraph", "Kismet", "KismetCompiler",
			"UMG", "UMGEditor", "Slate", "SlateCore",
			// Core story 24: the icons (PNG -> texture source).
			"ImageCore",
			// Core story 27: the window's OnPreviewKeyDown compares keys (EKeys).
			"InputCore",
			// UI design system story 10: core's own CommonUI style classes (the game's menu buttons in nucleus).
			"CommonUI",
		});
	}
}
