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
	const float PanelY = 24.0f;
	const float PanelW = 340.0f;
	const float PanelH = 162.0f;

	// Dark maritime telemetry card
	DrawRect(FLinearColor(0.02f, 0.05f, 0.09f, 0.72f), PanelX, PanelY, PanelW, PanelH);
	DrawRect(FLinearColor(0.18f, 0.68f, 0.85f, 0.90f), PanelX, PanelY, PanelW, 3.0f);

	DrawText(TEXT("R/V SAVVY  //  SURFACE OPERATIONS"), FLinearColor(0.86f, 0.95f, 1.0f, 1.0f), PanelX + 14.0f, PanelY + 12.0f, TitleFont, 1.0f, false);

	const float SpeedKts = Ship->GetSpeedKnots();
	const float Heading = Ship->GetHeadingDegrees();
	const int32 ThrottlePct = FMath::RoundToInt(Ship->GetThrottleNormalized() * 100.0f);
	const float WaveM = Ship->GetWaveElevationMeters();

	const FString Line1 = FString::Printf(TEXT("SPEED:    %5.1f kts    HDG: %03d deg"), SpeedKts, FMath::RoundToInt(Heading) % 360);
	const FString Line2 = FString::Printf(TEXT("THROTTLE: %+4d%%        HEAVE: %+0.2f m"), ThrottlePct, WaveM);
	const FString Line3 = FString::Printf(TEXT("MOOD:     %s"), *Ship->GetOceanMoodName());
	const FString Line4 = FString::Printf(TEXT("OCEAN:    %s"), Ship->IsUsingWaterPlugin() ? TEXT("UE5 WaterBodyOcean (Live Waves)") : TEXT("Fallback Gerstner Swell"));

	DrawText(Line1, FLinearColor(0.80f, 0.92f, 0.98f, 1.0f), PanelX + 14.0f, PanelY + 42.0f, BodyFont, 1.05f, false);
	DrawText(Line2, FLinearColor(0.80f, 0.92f, 0.98f, 1.0f), PanelX + 14.0f, PanelY + 66.0f, BodyFont, 1.05f, false);
	DrawText(Line3, FLinearColor(0.95f, 0.84f, 0.54f, 1.0f), PanelX + 14.0f, PanelY + 94.0f, BodyFont, 1.05f, false);
	DrawText(Line4, Ship->IsUsingWaterPlugin() ? FLinearColor(0.38f, 0.92f, 0.72f, 1.0f) : FLinearColor(0.92f, 0.68f, 0.35f, 1.0f), PanelX + 14.0f, PanelY + 120.0f, BodyFont, 1.0f, false);

	// Bottom-left compact controls bar
	const float HelpY = Canvas->SizeY - 46.0f;
	DrawRect(FLinearColor(0.02f, 0.05f, 0.09f, 0.68f), PanelX, HelpY, 690.0f, 28.0f);
	DrawText(
		TEXT("W/S Throttle   |   A/D Rudder   |   SPACE All Stop   |   RMB Drag Orbit   |   Scroll Zoom   |   T Weather/Time   |   H Hide HUD"),
		FLinearColor(0.78f, 0.88f, 0.94f, 0.95f),
		PanelX + 12.0f,
		HelpY + 6.0f,
		BodyFont,
		1.0f,
		false);
}
