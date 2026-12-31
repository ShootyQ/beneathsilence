#include "UI/BeneathHUD.h"

#include "Engine/Canvas.h"
#include "Engine/Engine.h"
#include "GameFramework/PlayerController.h"
#include "Ship/ResearchShip.h"
#include "Submarine/SubmarinePawn.h"

void ABeneathHUD::DrawHUD()
{
	Super::DrawHUD();

	if (!Canvas || !GEngine)
	{
		return;
	}

	const APlayerController* PC = GetOwningPlayerController();
	if (!PC)
	{
		return;
	}

	UFont* TitleFont = GEngine->GetMediumFont();
	UFont* BodyFont = GEngine->GetSmallFont();
	const float PanelX = 24.0f;
	const float PanelY = 20.0f;
	const float HelpY = Canvas->SizeY - 46.0f;

	// --- SUBMERSIBLE TELEMETRY MODE (COCKPIT 07 v2) ---
	if (const ASubmarinePawn* Sub = Cast<ASubmarinePawn>(PC->GetPawn()))
	{
		if (!Sub->IsHudVisible())
		{
			return;
		}

		const float PanelW = 378.0f;
		const float PanelH = 190.0f;

		DrawRect(FLinearColor(0.01f, 0.05f, 0.08f, 0.72f), PanelX, PanelY, PanelW, PanelH);
		DrawRect(FLinearColor(0.12f, 0.86f, 0.72f, 0.92f), PanelX, PanelY, PanelW, 3.0f);

		DrawText(TEXT("COCKPIT 07  //  DEEP SUBMERSIBLE"), FLinearColor(0.42f, 0.96f, 0.84f, 1.0f), PanelX + 14.0f, PanelY + 12.0f, TitleFont, 1.0f, false);

		const FString Line1 = FString::Printf(TEXT("DEPTH:  %5.1f m       PRESS: %4.1f atm"), Sub->GetDepthMeters(), Sub->GetPressureAtm());
		const FString Line2 = FString::Printf(TEXT("SPEED:  %5.1f kts     HDG:   %03d deg"), Sub->GetSpeedKnots(), FMath::RoundToInt(Sub->GetHeadingDegrees()) % 360);
		const FString Line3 = FString::Printf(TEXT("PITCH:  %+5.1f deg     ROLL:  %+5.1f deg"), Sub->GetPitchDegrees(), Sub->GetRollDegrees());
		const FString Line4 = FString::Printf(TEXT("SHIP:   %5.0f m       LIGHTS: %s  |  %s"),
			Sub->GetDistanceToShipMeters(),
			Sub->AreFloodlightsOn() ? TEXT("ON") : TEXT("OFF"),
			Sub->IsPanoramicView() ? TEXT("PANORAMA") : TEXT("COCKPIT"));

		DrawText(Line1, FLinearColor(0.84f, 0.97f, 1.0f, 1.0f), PanelX + 14.0f, PanelY + 42.0f, BodyFont, 1.0f, false);
		DrawText(Line2, FLinearColor(0.84f, 0.97f, 1.0f, 1.0f), PanelX + 14.0f, PanelY + 66.0f, BodyFont, 1.0f, false);
		DrawText(Line3, FLinearColor(0.76f, 0.92f, 0.96f, 1.0f), PanelX + 14.0f, PanelY + 90.0f, BodyFont, 1.0f, false);
		DrawText(Line4, FLinearColor(0.95f, 0.86f, 0.56f, 1.0f), PanelX + 14.0f, PanelY + 116.0f, BodyFont, 1.0f, false);

		if (Sub->IsLaunching())
		{
			DrawText(TEXT("STATUS: CRANE LAUNCH DEPLOYMENT..."), FLinearColor(1.0f, 0.78f, 0.30f, 1.0f), PanelX + 14.0f, PanelY + 144.0f, BodyFont, 1.0f, false);
		}
		else if (Sub->GetSonarPulseAlpha() > 0.02f)
		{
			const FString PingLine = FString::Printf(TEXT("SONAR PING: R/V SAVVY AT %.0f m  |  FLOOR -120 m"), Sub->GetDistanceToShipMeters());
			DrawText(PingLine, FLinearColor(0.24f, 1.0f, 0.62f, Sub->GetSonarPulseAlpha()), PanelX + 14.0f, PanelY + 144.0f, BodyFont, 1.0f, false);
		}
		else
		{
			const FString EnvLine = Sub->GetDepthMeters() > 0.4f ? (Sub->IsAssistedPiloting() ? TEXT("STATUS: SUBMERGED - HOLD RMB TO DRIVE") : TEXT("STATUS: SUBMERGED - MANUAL PILOTING")) : (Sub->IsAssistedPiloting() ? TEXT("STATUS: SURFACE - Q DIVE / RMB DRIVE") : TEXT("STATUS: SURFACE - Q DIVE / E RISE"));
			DrawText(EnvLine, FLinearColor(0.42f, 0.88f, 0.98f, 0.95f), PanelX + 14.0f, PanelY + 144.0f, BodyFont, 1.0f, false);
		}

		DrawRect(FLinearColor(0.01f, 0.05f, 0.08f, 0.70f), PanelX, HelpY, FMath::Min(1000.0f, static_cast<float>(Canvas->SizeX) - 48.0f), 28.0f);
		DrawText(
			Sub->IsAssistedPiloting()
				? TEXT("Hold RMB + mouse to drive | Release to hover | Q/E Dive/Rise | Space Stop | R Level | F8 Manual | C View | L Lights | F9 Recover")
				: TEXT("W/S Thrust | A/D Turn | Q/E Dive/Rise | RMB Look | Space Stop | F8 Assisted | C View | L Lights | F9 Recover"),
			FLinearColor(0.80f, 0.92f, 0.96f, 0.95f),
			PanelX + 12.0f,
			HelpY + 6.0f,
			BodyFont,
			1.0f,
			false);
		return;
	}

	// --- SURFACE SHIP TELEMETRY MODE (R/V SAVVY) ---
	const AResearchShip* Ship = Cast<AResearchShip>(PC->GetPawn());
	if (!Ship || !Ship->IsHudVisible())
	{
		return;
	}

	const float PanelW = 372.0f;
	const float PanelH = 204.0f;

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
	DrawText(FString::Printf(TEXT("F9 Launch Sub  |  V Cam: %s  |  Tab Panel"), *Ship->GetCameraModeName()), FLinearColor(0.45f, 0.88f, 0.98f, 0.98f), PanelX + 14.0f, PanelY + 172.0f, BodyFont, 0.95f, false);

	DrawRect(FLinearColor(0.02f, 0.05f, 0.09f, 0.68f), PanelX, HelpY, 860.0f, 28.0f);
	DrawText(
		TEXT("W/S Throttle  |  A/D Rudder  |  SPACE Stop  |  V Camera  |  RMB Look  |  Scroll Zoom  |  1-6 Waves  |  T Mood  |  F9 Sub  |  H Hide"),
		FLinearColor(0.78f, 0.88f, 0.94f, 0.95f),
		PanelX + 12.0f,
		HelpY + 6.0f,
		BodyFont,
		1.0f,
		false);
}
