#include "UI/BeneathHUD.h"

#include "Engine/Canvas.h"
#include "Engine/World.h"
#include "Engine/Texture2D.h"
#include "ImageUtils.h"
#include "HAL/IConsoleManager.h"
#include "Misc/Paths.h"
#include "Engine/Engine.h"
#include "GameFramework/PlayerController.h"
#include "Ship/ResearchShip.h"
#include "Submarine/SubmarinePawn.h"

static TAutoConsoleVariable<float> CVarMantaGlass(
	TEXT("bts.MantaGlass"), 1.f, TEXT("Manta canopy reflections: 0 off, 1 default, 3 maximum."));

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

		if (Sub->IsMantaView())
		{
			DrawManta(Sub);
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
			const FString PingLine = FString::Printf(TEXT("SONAR PING: R/V SAVVY AT %.0f m"), Sub->GetDistanceToShipMeters());
			DrawText(PingLine, FLinearColor(0.24f, 1.0f, 0.62f, Sub->GetSonarPulseAlpha()), PanelX + 14.0f, PanelY + 144.0f, BodyFont, 1.0f, false);
		}
		else if (!Sub->IsEngineRunning())
		{
			DrawText(TEXT("STATUS: MOTOR KILLED (SILENT DRIFT)  -  PRESS M TO START"), FLinearColor(1.0f, 0.68f, 0.28f, 1.0f), PanelX + 14.0f, PanelY + 144.0f, BodyFont, 1.0f, false);
		}
		else
		{
			const FString EnvLine = Sub->GetDepthMeters() > 0.4f ? (Sub->IsAssistedPiloting() ? TEXT("STATUS: SUBMERGED - HOLD RMB TO DRIVE") : TEXT("STATUS: SUBMERGED - MANUAL PILOTING")) : (Sub->IsAssistedPiloting() ? TEXT("STATUS: SURFACE - Q DIVE / RMB DRIVE") : TEXT("STATUS: SURFACE - Q DIVE / E RISE"));
			DrawText(EnvLine, FLinearColor(0.42f, 0.88f, 0.98f, 0.95f), PanelX + 14.0f, PanelY + 144.0f, BodyFont, 1.0f, false);
		}

		DrawRect(FLinearColor(0.01f, 0.05f, 0.08f, 0.70f), PanelX, HelpY, FMath::Min(1080.0f, static_cast<float>(Canvas->SizeX) - 48.0f), 28.0f);
		DrawText(
			Sub->IsAssistedPiloting()
				? TEXT("Hold RMB + mouse to drive | Q/E Dive/Rise | Space Stop | M Motor | R Level | F8 Manual | C View | L Lights | F9 Recover")
				: TEXT("W/S Thrust | A/D Turn | Q/E Dive/Rise | RMB Look | Space Stop | M Motor | F8 Assisted | C View | L Lights | F9 Recover"),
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

void ABeneathHUD::DrawManta(const ASubmarinePawn* Sub)
{
	if (!bMantaLoadAttempted)
	{
		bMantaLoadAttempted = true;
		MantaTexture = FImageUtils::ImportFileAsTexture2D(FPaths::ProjectContentDir() / TEXT("Manta/Manta.png"));
		CanopyTexture = FImageUtils::ImportFileAsTexture2D(FPaths::ProjectContentDir() / TEXT("Manta/Canopy.png"));
		if (!CanopyTexture)
			UE_LOG(LogTemp, Warning, TEXT("Manta reflections missing. Check Content/Manta/Canopy.png."));
		if (!MantaTexture)
			UE_LOG(LogTemp, Warning, TEXT("Manta dashboard missing. Check Content/Manta/Manta.png."));
	}

	// Atlas coordinates match Tools/Manta/Manta.svg. Reserve the middle of the
	// viewport for the live camera, with only two short pressure-ring corners.
	const float W = Canvas->SizeX, H = Canvas->SizeY;
	if (W <= 0.f || H <= 0.f) return;
	const float SX = W / 1680.f;
	const float SY = FMath::Min(SX, H / 945.f);
	const float Base = H - 150.f * SY;
	const FLinearColor Aqua(0.04f, 0.90f, 1.f);
	const FLinearColor Ice(0.65f, 0.98f, 1.f);
	const FLinearColor Amber(1.f, 0.48f, 0.09f);
	DrawCanopyReflections(Sub, W, H, Base);
	if (MantaTexture)
	{
		DrawTexture(MantaTexture.Get(), 0, Base, W, 150*SY, 0, 0, 1, 150.f/240.f);
		DrawTexture(MantaTexture.Get(), 0, 0, W, 78*SY, 0, 162.f/240.f, 1, 78.f/240.f);
	}
	else
	{
		DrawRect(FLinearColor(0.01f, 0.03f, 0.05f, 0.95f), 0, Base+30*SY, W, 120*SY);
	}

	UFont* Face = GEngine->GetMediumFont();
	auto Label = [&](const FString& Value, float X, float Y, float Height, float Width, FLinearColor Tint)
	{
		float TW = 0.f, TH = 0.f;
		GetTextSize(Value, TW, TH, Face, 1.f);
		if (TW <= 0.f || TH <= 0.f) return;
		const float Scale = FMath::Min(Height*SY/TH, Width*SX/TW);
		DrawText(Value, Tint, X*SX-TW*Scale*0.5f, Base+Y*SY-TH*Scale*0.5f, Face, Scale);
	};
	auto Stroke = [&](float X, float Y, float U, float V, FLinearColor Tint)
	{
		DrawLine(X*SX, Base+Y*SY, U*SX, Base+V*SY, Tint, FMath::Max(1.f, 1.5f*SY));
	};

	Label(FString::Printf(TEXT("%.1f kt"), Sub->GetSpeedKnots()), 524, 70, 19, 89, Ice);
	Label(
		!Sub->IsEngineRunning()
			? TEXT("MOTOR OFF [M]")
			: (Sub->AreFloodlightsOn() ? TEXT("LIGHTS ON") : TEXT("LIGHTS OFF")),
		524, 92, 14, 96,
		!Sub->IsEngineRunning() ? FLinearColor(1.0f, 0.68f, 0.28f) : Aqua);
	Label(FString::Printf(TEXT("%.1f m"), Sub->GetDepthMeters()), 758, 53, 26, 152, Ice);
	Stroke(840, 40, 840, 65, FLinearColor(0.05f,0.43f,0.48f));
	Label(FString::Printf(TEXT("%.2f bar"), Sub->GetPressureAtm()*1.01325f), 922, 53, 24, 152, Ice);

	// Plot clearance downward, scaling around the local relief.
	const TArray<float>& Profile = Sub->GetMantaProfile();
	float Low = TNumericLimits<float>::Max(), High = -1.f;
	for (float Sample : Profile)
	{
		if (Sample < 0.f) continue;
		Low = FMath::Min(Low, Sample);
		High = FMath::Max(High, Sample);
	}
	if (High >= 0.f)
	{
		const float Gain = 24.f / FMath::Max(4.f, High-Low);
		const float Mid = (High+Low)*0.5f;
		for (int32 I = 1; I < Profile.Num(); ++I)
		{
			if (Profile[I-1] < 0.f || Profile[I] < 0.f) continue;
			const float DX = 300.f / (Profile.Num()-1);
			Stroke(690+(I-1)*DX, 88+(Profile[I-1]-Mid)*Gain, 690+I*DX, 88+(Profile[I]-Mid)*Gain, Aqua);
		}
	}
	else Label(TEXT("NO BOTTOM RETURN"), 840, 88, 15, 275, Aqua);

	const float Phase = GetWorld()->GetTimeSeconds()*1.65f;
	Stroke(1185, 76, 1185+40*FMath::Sin(Phase), 76-34*FMath::Cos(Phase), Aqua);
	const float Pulse = Sub->GetSonarPulseAlpha();
	if (Pulse > 0.f)
	{
		const float Radius = 40.f*(1.f-Pulse);
		for (int32 I = 0; I < 32; ++I)
		{
			const float A = I*PI/16.f, B = (I+1)*PI/16.f;
			Stroke(1185+Radius*FMath::Cos(A), 76+0.86f*Radius*FMath::Sin(A),
				1185+Radius*FMath::Cos(B), 76+0.86f*Radius*FMath::Sin(B), FLinearColor(0.2f,1.f,1.f,Pulse));
		}
	}
	// Heading-up locator. Beyond 200 m the Savvy stays on the outer ring.
	if (const AResearchShip* Ship = Sub->GetMotherShip())
	{
		const FVector Local = FRotator(0.f, Sub->GetHeadingDegrees(), 0.f).UnrotateVector(
			Ship->GetActorLocation() - Sub->GetActorLocation());
		const float K = 38.f / FMath::Max(20000.f, float(Local.Size2D()));
		DrawRect(Amber, (1182+float(Local.Y)*K)*SX, Base+(73-0.86f*float(Local.X)*K)*SY, 6*SX, 6*SY);
		Label(FString::Printf(TEXT("R/V %.0f m"), Sub->GetDistanceToShipMeters()), 1304, 90, 16, 126, Amber);
	}
	Label(FString::Printf(TEXT("HDG %03d"), FMath::RoundToInt(Sub->GetHeadingDegrees())%360), 1304, 69, 18, 110, Ice);
	if (Sub->IsLaunching() || !Sub->IsAssistedPiloting())
		Label(Sub->IsLaunching() ? TEXT("LAUNCH") : TEXT("MANUAL"), 840, 132, 15, 110, Amber);
}

// The two halves of Canopy.png are independent, soft-edged highlights.
// Mirror the UVs on the right. Neither layer samples or tints the central view.
void ABeneathHUD::DrawCanopyReflections(const ASubmarinePawn* Sub, float W, float H, float Base)
{
	const float Strength = FMath::Clamp(CVarMantaGlass.GetValueOnGameThread(), 0.f, 3.f);
	if (!CanopyTexture || Strength <= 0.f) return;

	const AResearchShip* Ship = Sub->GetMotherShip();
	const float Depth = FMath::Max(0.f, Sub->GetDepthMeters());
	float SunSide = 0.f;
	float Day = 0.f;
	if (Ship)
	{
		// Directional light yaw points away from the sun.
		const FRotator ToSun(Ship->GetSunElevationDeg(), Ship->GetSunYawDeg() + 180.f, 0.f);
		const FVector LocalSun = Sub->GetActorTransform().InverseTransformVectorNoScale(ToSun.Vector());
		SunSide = float(LocalSun.Y);
		const float Weather = Ship->GetOceanMood() == EOceanMoodPreset::MoonlitNight ? 0.04f :
			(Ship->GetOceanMood() == EOceanMoodPreset::HeavyStormFog ? 0.24f : 1.f);
		Day = Weather * FMath::Exp(-Depth / 42.f) *
			FMath::Clamp(0.35f + float(LocalSun.Z)*0.65f, 0.f, 1.f);
	}

	const float Width = FMath::Min(W * 0.225f, H * 0.4f);
	const float Rise = FMath::Sin(FMath::DegreesToRadians(Sub->GetPitchDegrees()));
	for (int32 Side = -1; Side <= 1; Side += 2)
	{
		const float StartU = Side > 0 ? 1.f : 0.f;
		const float GlintW = Width * (0.94f + 0.06f * Side * SunSide);
		const float Glint = Strength * Day * (0.092f + 0.065f * Side * SunSide);
		if (Glint > 0.001f)
		{
			DrawTexture(CanopyTexture.Get(), Side > 0 ? W-GlintW : 0.f, H*(0.01f-0.045f*Rise),
				GlintW, H*0.49f, StartU, 0.f, -float(Side), 0.5f, FLinearColor(1.f,1.f,1.f,Glint));
		}

		// Keep the cabin lights visible at night without lighting up the abyss.
		const float Echo = Strength * (0.091f - 0.035f*Day + 0.018f*Sub->GetSonarPulseAlpha());
		DrawTexture(CanopyTexture.Get(), Side > 0 ? W-Width : 0.f, Base-0.31f*H,
			Width, H*0.37f, StartU, 0.5f, -float(Side), 0.5f, FLinearColor(1.f,1.f,1.f,Echo));
	}
}
