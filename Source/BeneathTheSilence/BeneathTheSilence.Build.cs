using UnrealBuildTool;

public class BeneathTheSilence : ModuleRules
{
	public BeneathTheSilence(ReadOnlyTargetRules Target) : base(Target)
	{
		PCHUsage = PCHUsageMode.UseExplicitOrSharedPCHs;
		PublicIncludePaths.Add(ModuleDirectory);

		PublicDependencyModuleNames.AddRange(new string[]
		{
			"Core",
			"CoreUObject",
			"Engine",
			"InputCore",
			"EnhancedInput",
			"Water",
			"Slate",
			"SlateCore",
			"AssetRegistry",
			"PhysicsCore"
		});

		RuntimeDependencies.Add("$(ProjectDir)/Content/Manta/Manta.png", StagedFileType.NonUFS);

		PrivateDependencyModuleNames.AddRange(new string[]
		{
		});
	}
}
