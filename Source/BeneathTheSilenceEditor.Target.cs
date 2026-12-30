using UnrealBuildTool;
using System.Collections.Generic;

public class BeneathTheSilenceEditorTarget : TargetRules
{
	public BeneathTheSilenceEditorTarget(TargetInfo Target) : base(Target)
	{
		Type = TargetType.Editor;
		DefaultBuildSettings = BuildSettingsVersion.Latest;
		IncludeOrderVersion = EngineIncludeOrderVersion.Latest;
		ExtraModuleNames.Add("BeneathTheSilence");
	}
}
