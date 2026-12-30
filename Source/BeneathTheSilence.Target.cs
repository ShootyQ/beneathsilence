using UnrealBuildTool;
using System.Collections.Generic;

public class BeneathTheSilenceTarget : TargetRules
{
	public BeneathTheSilenceTarget(TargetInfo Target) : base(Target)
	{
		Type = TargetType.Game;
		DefaultBuildSettings = BuildSettingsVersion.Latest;
		IncludeOrderVersion = EngineIncludeOrderVersion.Latest;
		ExtraModuleNames.Add("BeneathTheSilence");
	}
}
