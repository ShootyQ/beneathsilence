#include "UI/BeneathHUD.h"

#include "Engine/Canvas.h"
#include "Engine/Engine.h"
#include "GameFramework/PlayerController.h"
#include "Ship/ResearchShip.h"

void ABeneathHUD::DrawHUD()
{
	Super::DrawHUD();

	if (!Canvas || !GEngine)
	{
		return;
	}

	const APlayerController* PC = GetOwningPlayerController();
	const AResearchShip* Ship = PC ? Cast<AResearchShip>(PC->GetPawn()) : nullptr;
	if (!Ship || !Ship->IsHudVisible())
	{
		return;
	}

	UFont* TitleFont = GEngine->GetMediumFont();
	UFont* BodyFont = GEngine->GetSmallFont();

	const float PanelX = 24.0f;
	const float PanelY = 20.0f;
	const float PanelW = 372.0f;
	const float PanelH = 204.0f;

	// Dark maritime telemetry card
	DrawRect(FLinearColor(0.02f, 0.05f, 0.09f, 0.74f), PanelX, PanelY, PanelW, PanelH);
	DrawRect(FLinearColor(0.18f, 0.68f, 0.86f, 0.90f), PanelX, PanelY, PanelW, 3.0f);

	DrawText(TEXT("R/V SAVVY  //  SURFACE OPERATIONS"), FLinearColor(0.86f, 0.95f, 1.0f, 1.0f), PanelX + 14.0f, PanelY + 12.0f, TitleFont, 1.0f, false);

	const float SpeedKts = Ship->GetSpeedKnots();
	const float Heading = Ship->GetHeadingDegrees();
	const int32 ThrottlePct = FMath::RoundToInt(Ship->GetThrottleNormalized() * 100.0f);
	const float WaveM = Ship->GetWaveElevationMeters();
	const float PitchDeg = Ship->GetPitchDegrees();
	const float RollDeg = Ship->GetRollDegrees();
	const float MassT = Ship->GetVesselMassTonnes();
	const float SubPct = Ship->GetSubmergedHullPercent();
	const float SlamG = Ship->GetBowSlamG();

	const FString Line1 = FString::Printf(TEXT("SPEED:   %5.1f kts     HDG: %03d deg     THR: %+4d%%"), SpeedKts, FMath::RoundToInt(Heading) % 360, ThrottlePct);
	const FString Line2 = FString::Printf(TEXT("PITCH:  %+5.1f deg     ROLL: %+5.1f deg   HEAVE: %+0.2fm"), PitchDeg, RollDeg, WaveM);
	const FString Line3 = FString::Printf(TEXT("MASS:   %4.0f t         HULL: %3.0f%% wet   SLAM: %.2f G"), MassT, SubPct, SlamG);
	const FString Line4 = FString::Printf(TEXT("SEA:    %s (~%.1fm)  |  %s"), *Ship->GetSeaStateName(), Ship->GetEstimatedWaveHeightMeters(), *Ship->GetOceanMoodName());
	const FString Line5 = FString::Printf(TEXT("OCEAN:  %s"), Ship->IsUsingWaterPlugin() ? TEXT("UE 5.9 WaterBodyOcean (Live Gerstner)") : TEXT("Fallback Swell"));

	DrawText(Line1, FLinearColor(0.82f, 0.94f, 1.0f, 1.0f), PanelX + 14.0f, PanelY + 42.0f, BodyFont, 1.0f, false);
	DrawText(Line2, FLinearColor(0.82f, 0.94f, 1.0f, 1.0f), PanelX + 14.0f, PanelY + 66.0f, BodyFont, 1.0f, false);
	DrawText(Line3, SlamG > 0.35f ? FLinearColor(1.0f, 0.56f, 0.34f, 1.0f) : FLinearColor(0.76f, 0.90f, 0.96f, 1.0f), PanelX + 14.0f, PanelY + 90.0f, BodyFont, 1.0f, false);
	DrawText(Line4, FLinearColor(0.95f, 0.85f, 0.54f, 1.0f), PanelX + 14.0f, PanelY + 118.0f, BodyFont, 1.0f, false);
	DrawText(Line5, Ship->IsUsingWaterPlugin() ? FLinearColor(0.38f, 0.92f, 0.72f, 1.0f) : FLinearColor(0.92f, 0.68f, 0.35f, 1.0f), PanelX + 14.0f, PanelY + 144.0f, BodyFont, 1.0f, false);
	DrawText(TEXT("1-6 Sea State   |   [ / ] Wave Height   |   Tab Controls Panel"), FLinearColor(0.62f, 0.76f, 0.86f, 0.95f), PanelX + 14.0f, PanelY + 172.0f, BodyFont, 0.95f, false);

	// Bottom-left compact controls bar
	const float HelpY = Canvas->SizeY - 46.0f;
	DrawRect(FLinearColor(0.02f, 0.05f, 0.09f, 0.68f), PanelX, HelpY, 740.0f, 28.0f);
	DrawText(
		TEXT("W/S Throttle  |  A/D Rudder  |  SPACE Stop  |  RMB Drag Orbit  |  Scroll Zoom  |  1-6 Waves  |  T Mood  |  Tab Panel  |  H Hide"),
		FLinearColor(0.78f, 0.88f, 0.94f, 0.95f),
		PanelX + 12.0f,
		HelpY + 6.0f,
		BodyFont,
		1.0f,
		false);
}
