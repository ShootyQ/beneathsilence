#include "Ship/ResearchShip.h"

#include "Ocean/OceanWaveSampler.h"

#include "Camera/CameraComponent.h"
#include "Components/AudioComponent.h"
#include "Components/DirectionalLightComponent.h"
#include "Components/ExponentialHeightFogComponent.h"
#include "Components/PointLightComponent.h"
#include "Components/SceneComponent.h"
#include "Components/StaticMeshComponent.h"
#include "Engine/DirectionalLight.h"
#include "Engine/ExponentialHeightFog.h"
#include "Engine/LocalPlayer.h"
#include "Engine/StaticMesh.h"
#include "EngineUtils.h"
#include "EnhancedInputComponent.h"
#include "EnhancedInputSubsystems.h"
#include "GameFramework/PlayerController.h"
#include "GameFramework/SpringArmComponent.h"
#include "InputAction.h"
#include "InputCoreTypes.h"
#include "InputMappingContext.h"
#include "InputModifiers.h"
#include "Sound/SoundBase.h"

namespace
{
	// Six hydrodynamic buoyancy sample stations in Actor local space (cm): +X = Bow, +Y = Starboard
	const FVector StationBow(1450.0f, 0.0f, 0.0f);
	const FVector StationStern(-1450.0f, 0.0f, 0.0f);
	const FVector StationPortFore(600.0f, -340.0f, 0.0f);
	const FVector StationStbdFore(600.0f, 340.0f, 0.0f);
	const FVector StationPortAft(-650.0f, -370.0f, 0.0f);
	const FVector StationStbdAft(-650.0f, 370.0f, 0.0f);
}

AResearchShip::AResearchShip()
{
	PrimaryActorTick.bCanEverTick = true;
	AutoPossessPlayer = EAutoReceiveInput::Player0;

	RootPivot = CreateDefaultSubobject<USceneComponent>(TEXT("RootPivot"));
	SetRootComponent(RootPivot);

	ModelPivot = CreateDefaultSubobject<USceneComponent>(TEXT("ModelPivot"));
	ModelPivot->SetupAttachment(RootPivot);
	ModelPivot->SetRelativeLocation(FVector(0.0f, 0.0f, WaterlineOffsetCm));
	ModelPivot->SetRelativeRotation(FRotator(0.0f, MeshYawOffsetDeg, 0.0f));

	ShipMesh = CreateDefaultSubobject<UStaticMeshComponent>(TEXT("ShipMesh"));
	ShipMesh->SetupAttachment(ModelPivot);
	ShipMesh->SetCollisionProfileName(TEXT("BlockAllDynamic"));
	ShipMesh->SetCastShadow(true);

	CameraBoom = CreateDefaultSubobject<USpringArmComponent>(TEXT("CameraBoom"));
	CameraBoom->SetupAttachment(RootPivot);
	CameraBoom->SetRelativeLocation(FVector(0.0f, 0.0f, 520.0f));
	CameraBoom->TargetArmLength = TargetArmLengthCm;
	CameraBoom->bDoCollisionTest = false;
	CameraBoom->bUsePawnControlRotation = false;
	CameraBoom->bInheritPitch = false;
	CameraBoom->bInheritRoll = false;
	CameraBoom->bInheritYaw = false;
	CameraBoom->bEnableCameraLag = true;
	CameraBoom->CameraLagSpeed = 4.5f;
	CameraBoom->bEnableCameraRotationLag = true;
	CameraBoom->CameraRotationLagSpeed = 7.0f;
	CameraBoom->SetWorldRotation(FRotator(OrbitPitchDeg, OrbitYawDeg, 0.0f));

	OrbitCamera = CreateDefaultSubobject<UCameraComponent>(TEXT("OrbitCamera"));
	OrbitCamera->SetupAttachment(CameraBoom, USpringArmComponent::SocketName);
	OrbitCamera->FieldOfView = 60.0f;

	DieselAudioComponent = CreateDefaultSubobject<UAudioComponent>(TEXT("DieselAudioComponent"));
	DieselAudioComponent->SetupAttachment(ModelPivot);
	DieselAudioComponent->SetRelativeLocation(FVector(-350.0f, 0.0f, 150.0f));
	DieselAudioComponent->bAutoActivate = false;
	DieselAudioComponent->bAllowSpatialization = false;

	// Maritime navigation & research deck lights (in Actor +X forward, +Y starboard space)
	auto SetupShipLight = [this](const TCHAR* Name, const FVector& OffsetCm, const FLinearColor& Color, float AttenuationRadiusCm)
	{
		UPointLightComponent* Light = CreateDefaultSubobject<UPointLightComponent>(Name);
		Light->SetupAttachment(RootPivot);
		Light->SetRelativeLocation(OffsetCm);
		Light->SetLightColor(Color);
		Light->SetIntensity(0.0f);
		Light->SetAttenuationRadius(AttenuationRadiusCm);
		Light->SetCastShadows(false);
		Light->SetVisibility(false);
		return Light;
	};

	PortNavLight = SetupShipLight(TEXT("PortNavLight"), FVector(520.0f, -390.0f, 565.0f), FLinearColor(1.0f, 0.12f, 0.06f), 1800.0f);
	StarboardNavLight = SetupShipLight(TEXT("StarboardNavLight"), FVector(520.0f, 390.0f, 565.0f), FLinearColor(0.10f, 1.0f, 0.32f), 1800.0f);
	MastheadLight = SetupShipLight(TEXT("MastheadLight"), FVector(350.0f, 0.0f, 885.0f), FLinearColor(1.0f, 0.96f, 0.85f), 2600.0f);
	AftDeckFlood = SetupShipLight(TEXT("AftDeckFlood"), FVector(-900.0f, 0.0f, 640.0f), FLinearColor(1.0f, 0.86f, 0.66f), 3800.0f);
}

void AResearchShip::OnConstruction(const FTransform& Transform)
{
	Super::OnConstruction(Transform);

	if (ModelPivot)
	{
		ModelPivot->SetRelativeLocation(FVector(0.0f, 0.0f, WaterlineOffsetCm));
		ModelPivot->SetRelativeRotation(FRotator(0.0f, MeshYawOffsetDeg, 0.0f));
	}
}

void AResearchShip::BeginPlay()
{
	Super::BeginPlay();

	HeadingDeg = GetActorRotation().Yaw;
	CurrentHeaveCm = GetActorLocation().Z;

	if (ModelPivot)
	{
		ModelPivot->SetRelativeLocation(FVector(0.0f, 0.0f, WaterlineOffsetCm));
		ModelPivot->SetRelativeRotation(FRotator(0.0f, MeshYawOffsetDeg, 0.0f));
	}

	if (CameraBoom)
	{
		CameraBoom->TargetArmLength = TargetArmLengthCm;
		CameraBoom->SetWorldRotation(FRotator(OrbitPitchDeg, OrbitYawDeg, 0.0f));
	}

	if (ShipMesh && !ShipMesh->GetStaticMesh())
	{
		static const TCHAR* DefaultShipMeshPaths[] = {
			TEXT("/Game/Assets/Ship/the_savvy_research.the_savvy_research"),
			TEXT("/Game/Assets/Ship/SM_the_savvy_research.SM_the_savvy_research")
		};
		for (const TCHAR* MeshPath : DefaultShipMeshPaths)
		{
			if (UStaticMesh* LoadedMesh = LoadObject<UStaticMesh>(nullptr, MeshPath))
			{
				ShipMesh->SetStaticMesh(LoadedMesh);
				break;
			}
		}
	}

	if (!DieselLoopSound)
	{
		DieselLoopSound = LoadObject<USoundBase>(nullptr, TEXT("/Game/Assets/Audio/Ship/ship_diesel_idle_loop.ship_diesel_idle_loop"));
	}

	if (DieselLoopSound && DieselAudioComponent)
	{
		DieselAudioComponent->SetSound(DieselLoopSound);
		DieselAudioComponent->SetVolumeMultiplier(0.55f);
		DieselAudioComponent->SetPitchMultiplier(0.92f);
		DieselAudioComponent->Play();
	}

	RegisterInputContext();
	ApplyOceanMood(CurrentMood);
}

void AResearchShip::BuildRuntimeInputMappings()
{
	if (RuntimeMappingContext)
	{
		return;
	}

	RuntimeMappingContext = NewObject<UInputMappingContext>(this, TEXT("IMC_ResearchShipRuntime"));

	auto CreateAction = [this](const TCHAR* Name, EInputActionValueType ValueType)
	{
		UInputAction* Action = NewObject<UInputAction>(this, Name);
		Action->ValueType = ValueType;
		return Action;
	};

	IA_Throttle = CreateAction(TEXT("IA_ShipThrottle"), EInputActionValueType::Axis1D);
	IA_Steer = CreateAction(TEXT("IA_ShipSteer"), EInputActionValueType::Axis1D);
	IA_AllStop = CreateAction(TEXT("IA_ShipAllStop"), EInputActionValueType::Boolean);
	IA_OrbitLook = CreateAction(TEXT("IA_ShipOrbitLook"), EInputActionValueType::Axis2D);
	IA_Zoom = CreateAction(TEXT("IA_ShipZoom"), EInputActionValueType::Axis1D);
	IA_CycleMood = CreateAction(TEXT("IA_CycleOceanMood"), EInputActionValueType::Boolean);
	IA_ToggleHud = CreateAction(TEXT("IA_ToggleHud"), EInputActionValueType::Boolean);

	auto AddNegatedKey = [this](UInputAction* Action, FKey Key)
	{
		FEnhancedActionKeyMapping& Mapping = RuntimeMappingContext->MapKey(Action, Key);
		Mapping.Modifiers.Add(NewObject<UInputModifierNegate>(RuntimeMappingContext));
	};

	// Helm controls
	RuntimeMappingContext->MapKey(IA_Throttle, EKeys::W);
	RuntimeMappingContext->MapKey(IA_Throttle, EKeys::Up);
	AddNegatedKey(IA_Throttle, EKeys::S);
	AddNegatedKey(IA_Throttle, EKeys::Down);

	RuntimeMappingContext->MapKey(IA_Steer, EKeys::D);
	RuntimeMappingContext->MapKey(IA_Steer, EKeys::Right);
	AddNegatedKey(IA_Steer, EKeys::A);
	AddNegatedKey(IA_Steer, EKeys::Left);

	RuntimeMappingContext->MapKey(IA_AllStop, EKeys::SpaceBar);

	// Camera & atmosphere controls
	RuntimeMappingContext->MapKey(IA_OrbitLook, EKeys::Mouse2D);
	RuntimeMappingContext->MapKey(IA_Zoom, EKeys::MouseWheelAxis);
	RuntimeMappingContext->MapKey(IA_CycleMood, EKeys::T);
	RuntimeMappingContext->MapKey(IA_ToggleHud, EKeys::H);
}

void AResearchShip::RegisterInputContext()
{
	BuildRuntimeInputMappings();

	if (APlayerController* PC = Cast<APlayerController>(GetController()))
	{
		if (ULocalPlayer* LocalPlayer = PC->GetLocalPlayer())
		{
			if (UEnhancedInputLocalPlayerSubsystem* InputSubsystem = LocalPlayer->GetSubsystem<UEnhancedInputLocalPlayerSubsystem>())
			{
				InputSubsystem->AddMappingContext(RuntimeMappingContext, 0);
			}
		}
	}
}

void AResearchShip::SetupPlayerInputComponent(UInputComponent* PlayerInputComponent)
{
	Super::SetupPlayerInputComponent(PlayerInputComponent);

	BuildRuntimeInputMappings();
	RegisterInputContext();

	if (UEnhancedInputComponent* EnhancedInput = Cast<UEnhancedInputComponent>(PlayerInputComponent))
	{
		EnhancedInput->BindAction(IA_Throttle, ETriggerEvent::Triggered, this, &AResearchShip::OnThrottleInput);
		EnhancedInput->BindAction(IA_Steer, ETriggerEvent::Triggered, this, &AResearchShip::OnSteerInput);
		EnhancedInput->BindAction(IA_AllStop, ETriggerEvent::Started, this, &AResearchShip::OnAllStopInput);
		EnhancedInput->BindAction(IA_OrbitLook, ETriggerEvent::Triggered, this, &AResearchShip::OnOrbitLookInput);
		EnhancedInput->BindAction(IA_Zoom, ETriggerEvent::Triggered, this, &AResearchShip::OnZoomInput);
		EnhancedInput->BindAction(IA_CycleMood, ETriggerEvent::Started, this, &AResearchShip::CycleOceanMood);
		EnhancedInput->BindAction(IA_ToggleHud, ETriggerEvent::Started, this, &AResearchShip::OnToggleHudInput);
	}
}

void AResearchShip::OnThrottleInput(const FInputActionValue& Value)
{
	ThrottleInputFrame = FMath::Clamp(Value.Get<float>(), -1.0f, 1.0f);
}

void AResearchShip::OnSteerInput(const FInputActionValue& Value)
{
	SteerInputFrame = FMath::Clamp(Value.Get<float>(), -1.0f, 1.0f);
}

void AResearchShip::OnAllStopInput()
{
	Throttle = 0.0f;
}

void AResearchShip::OnOrbitLookInput(const FInputActionValue& Value)
{
	const APlayerController* PC = Cast<APlayerController>(GetController());
	if (!PC || !PC->IsInputKeyDown(EKeys::RightMouseButton))
	{
		return;
	}

	const FVector2D LookDelta = Value.Get<FVector2D>();
	OrbitYawDeg = FRotator::NormalizeAxis(OrbitYawDeg + LookDelta.X * CameraOrbitSensitivity);
	OrbitPitchDeg = FMath::Clamp(OrbitPitchDeg + LookDelta.Y * CameraOrbitSensitivity, -72.0f, -3.5f);
}

void AResearchShip::OnZoomInput(const FInputActionValue& Value)
{
	const float WheelDelta = Value.Get<float>();
	TargetArmLengthCm = FMath::Clamp(TargetArmLengthCm - WheelDelta * CameraZoomStepCm, MinCameraDistanceCm, MaxCameraDistanceCm);
}

void AResearchShip::OnToggleHudInput()
{
	bShowHud = !bShowHud;
}

void AResearchShip::Tick(float DeltaTime)
{
	Super::Tick(DeltaTime);

	const float ClampedDt = FMath::Min(DeltaTime, 0.05f);

	// Integrate throttle and rudder smoothly from this frame's inputs
	if (FMath::Abs(ThrottleInputFrame) > 0.01f)
	{
		Throttle = FMath::Clamp(Throttle + ThrottleInputFrame * ThrottleRate * ClampedDt, -0.45f, 1.0f);
	}
	Rudder = FMath::Lerp(Rudder, SteerInputFrame, FMath::Clamp(RudderResponse * ClampedDt, 0.0f, 1.0f));

	ThrottleInputFrame = 0.0f;
	SteerInputFrame = 0.0f;

	UpdateNavigation(ClampedDt);
	UpdateBuoyancy(ClampedDt);
	UpdateDieselAudio(ClampedDt);

	if (CameraBoom)
	{
		CameraBoom->TargetArmLength = FMath::FInterpTo(CameraBoom->TargetArmLength, TargetArmLengthCm, ClampedDt, 7.5f);
		CameraBoom->SetWorldRotation(FRotator(OrbitPitchDeg, OrbitYawDeg, 0.0f));
	}
}

void AResearchShip::UpdateNavigation(float DeltaTime)
{
	const float TargetSpeed = Throttle * (Throttle >= 0.0f ? MaxAheadSpeedCmS : MaxAsternSpeedCmS);
	ForwardSpeedCmS = FMath::Lerp(ForwardSpeedCmS, TargetSpeed, FMath::Clamp(AccelResponse * DeltaTime, 0.0f, 1.0f));

	const float SpeedRatio = FMath::Clamp(FMath::Abs(ForwardSpeedCmS) / FMath::Max(MaxAheadSpeedCmS, 1.0f), 0.0f, 1.0f);
	const float TurnAuthority = FMath::Lerp(0.30f, 1.0f, SpeedRatio);
	const float SteerSign = (ForwardSpeedCmS < -25.0f) ? -1.0f : 1.0f;
	HeadingDeg = FRotator::NormalizeAxis(HeadingDeg + Rudder * MaxTurnRateDegS * TurnAuthority * SteerSign * DeltaTime);

	const float HeadingRad = FMath::DegreesToRadians(HeadingDeg);
	const FVector ForwardXY(FMath::Cos(HeadingRad), FMath::Sin(HeadingRad), 0.0f);

	FVector Loc = GetActorLocation();
	Loc += ForwardXY * ForwardSpeedCmS * DeltaTime;
	SetActorLocation(Loc);
}

void AResearchShip::UpdateBuoyancy(float DeltaTime)
{
	const FQuat YawQuat(FVector::UpVector, FMath::DegreesToRadians(HeadingDeg));
	const FVector CenterXY(GetActorLocation().X, GetActorLocation().Y, 0.0f);

	bool bAnyWaterPlugin = false;
	const float HBow = SampleStationHeight(CenterXY, YawQuat, StationBow, bAnyWaterPlugin);
	const float HStern = SampleStationHeight(CenterXY, YawQuat, StationStern, bAnyWaterPlugin);
	const float HPortFore = SampleStationHeight(CenterXY, YawQuat, StationPortFore, bAnyWaterPlugin);
	const float HStbdFore = SampleStationHeight(CenterXY, YawQuat, StationStbdFore, bAnyWaterPlugin);
	const float HPortAft = SampleStationHeight(CenterXY, YawQuat, StationPortAft, bAnyWaterPlugin);
	const float HStbdAft = SampleStationHeight(CenterXY, YawQuat, StationStbdAft, bAnyWaterPlugin);
	bLastSampleFromWaterPlugin = bAnyWaterPlugin;

	const float TargetHeaveCm = (HBow + HStern + HPortFore + HStbdFore + HPortAft + HStbdAft) / 6.0f;

	// Pitch positive = bow up in Unreal (+Y pitch lifts +X bow)
	const float WavePitchDeg = FMath::RadiansToDegrees(FMath::Atan2(HBow - HStern, 2900.0f)) * 0.90f;
	const float SpeedTrimDeg = FMath::Clamp(ForwardSpeedCmS / FMath::Max(MaxAheadSpeedCmS, 1.0f), -0.3f, 1.0f) * 1.4f;
	const float TargetPitchDeg = FMath::Clamp(WavePitchDeg + SpeedTrimDeg, -MaxPitchDeg, MaxPitchDeg);

	// Roll positive = starboard down / port up in Unreal (+X roll dips +Y starboard)
	const float PortAvg = (HPortFore + HPortAft) * 0.5f;
	const float StbdAvg = (HStbdFore + HStbdAft) * 0.5f;
	const float WaveRollDeg = FMath::RadiansToDegrees(FMath::Atan2(PortAvg - StbdAvg, 710.0f)) * 0.80f;
	const float TurnHeelDeg = -Rudder * FMath::Clamp(ForwardSpeedCmS / FMath::Max(MaxAheadSpeedCmS, 1.0f), 0.0f, 1.0f) * 3.2f;
	const float TargetRollDeg = FMath::Clamp(WaveRollDeg + TurnHeelDeg, -MaxRollDeg, MaxRollDeg);

	// Second-order damped spring integration for authentic heavy-hull inertia
	const float HeaveAcc = (TargetHeaveCm - CurrentHeaveCm) * HeaveStiffness - HeaveVelCmS * HeaveDamping;
	HeaveVelCmS = FMath::Clamp(HeaveVelCmS + HeaveAcc * DeltaTime, -4000.0f, 4000.0f);
	CurrentHeaveCm += HeaveVelCmS * DeltaTime;

	const float PitchAcc = (TargetPitchDeg - CurrentPitchDeg) * PitchStiffness - PitchVelDegS * PitchDamping;
	PitchVelDegS = FMath::Clamp(PitchVelDegS + PitchAcc * DeltaTime, -120.0f, 120.0f);
	CurrentPitchDeg = FMath::Clamp(CurrentPitchDeg + PitchVelDegS * DeltaTime, -MaxPitchDeg * 1.5f, MaxPitchDeg * 1.5f);

	const float RollAcc = (TargetRollDeg - CurrentRollDeg) * RollStiffness - RollVelDegS * RollDamping;
	RollVelDegS = FMath::Clamp(RollVelDegS + RollAcc * DeltaTime, -120.0f, 120.0f);
	CurrentRollDeg = FMath::Clamp(CurrentRollDeg + RollVelDegS * DeltaTime, -MaxRollDeg * 1.5f, MaxRollDeg * 1.5f);

	if (!FMath::IsFinite(CurrentHeaveCm) || !FMath::IsFinite(CurrentPitchDeg) || !FMath::IsFinite(CurrentRollDeg))
	{
		CurrentHeaveCm = 0.0f;
		HeaveVelCmS = 0.0f;
		CurrentPitchDeg = 0.0f;
		PitchVelDegS = 0.0f;
		CurrentRollDeg = 0.0f;
		RollVelDegS = 0.0f;
	}

	FVector Loc = GetActorLocation();
	Loc.Z = CurrentHeaveCm;
	SetActorLocation(Loc);
	SetActorRotation(FRotator(CurrentPitchDeg, HeadingDeg, CurrentRollDeg));
}

float AResearchShip::SampleStationHeight(const FVector& CenterXY, const FQuat& YawQuat, const FVector& LocalStationCm, bool& bOutWaterPlugin)
{
	const FVector WorldSamplePos = CenterXY + YawQuat.RotateVector(LocalStationCm);
	const FOceanWaveSampler::FSampleResult Sample = FOceanWaveSampler::SampleSurfaceHeight(GetWorld(), WorldSamplePos, FallbackSwellScale);
	bOutWaterPlugin = bOutWaterPlugin || Sample.bFromWaterPlugin;
	return Sample.SurfaceZ;
}

void AResearchShip::UpdateDieselAudio(float DeltaTime)
{
	if (!DieselAudioComponent || !DieselAudioComponent->IsPlaying())
	{
		return;
	}

	const float LoadFactor = FMath::Clamp(FMath::Max(FMath::Abs(Throttle), FMath::Abs(ForwardSpeedCmS) / FMath::Max(MaxAheadSpeedCmS, 1.0f)), 0.0f, 1.0f);
	const float DistanceRatio = FMath::Clamp((CameraBoom ? CameraBoom->TargetArmLength : 4600.0f) / MaxCameraDistanceCm, 0.0f, 1.0f);

	const float TargetPitch = FMath::Lerp(0.88f, 1.30f, LoadFactor);
	const float TargetVolume = FMath::Lerp(0.50f, 0.95f, LoadFactor) * FMath::Lerp(1.0f, 0.42f, DistanceRatio);

	DieselAudioComponent->SetPitchMultiplier(FMath::FInterpTo(DieselAudioComponent->PitchMultiplier, TargetPitch, DeltaTime, 3.0f));
	DieselAudioComponent->SetVolumeMultiplier(FMath::FInterpTo(DieselAudioComponent->VolumeMultiplier, TargetVolume, DeltaTime, 3.5f));
}

void AResearchShip::SetDieselLoopSound(USoundBase* NewSound)
{
	DieselLoopSound = NewSound;
	if (DieselAudioComponent && DieselLoopSound)
	{
		DieselAudioComponent->SetSound(DieselLoopSound);
		if (HasActorBegunPlay())
		{
			DieselAudioComponent->Play();
		}
	}
}

void AResearchShip::SetShipStaticMesh(UStaticMesh* NewMesh)
{
	if (ShipMesh && NewMesh)
	{
		ShipMesh->SetStaticMesh(NewMesh);
	}
}

void AResearchShip::CycleOceanMood()
{
	const uint8 NextIndex = (static_cast<uint8>(CurrentMood) + 1) % 5;
	ApplyOceanMood(static_cast<EOceanMoodPreset>(NextIndex));
}

void AResearchShip::ApplyOceanMood(EOceanMoodPreset Preset)
{
	CurrentMood = Preset;

	FRotator SunRot(-26.0f, -55.0f, 0.0f);
	float SunLux = 10.0f;
	FLinearColor SunColor(1.0f, 0.94f, 0.85f);
	float FogDensity = 0.008f;
	FLinearColor FogColor(0.36f, 0.50f, 0.62f);
	float NightLights = 0.0f;

	switch (Preset)
	{
	case EOceanMoodPreset::GoldenMorning:
		SunRot = FRotator(-22.0f, -50.0f, 0.0f);
		SunLux = 9.5f;
		SunColor = FLinearColor(1.0f, 0.91f, 0.78f);
		FogDensity = 0.007f;
		FogColor = FLinearColor(0.42f, 0.55f, 0.66f);
		NightLights = 0.0f;
		break;

	case EOceanMoodPreset::TropicalNoon:
		SunRot = FRotator(-64.0f, -35.0f, 0.0f);
		SunLux = 12.0f;
		SunColor = FLinearColor(1.0f, 0.98f, 0.94f);
		FogDensity = 0.0035f;
		FogColor = FLinearColor(0.34f, 0.58f, 0.75f);
		NightLights = 0.0f;
		break;

	case EOceanMoodPreset::DramaticSunset:
		SunRot = FRotator(-7.5f, -72.0f, 0.0f);
		SunLux = 6.5f;
		SunColor = FLinearColor(1.0f, 0.58f, 0.30f);
		FogDensity = 0.011f;
		FogColor = FLinearColor(0.54f, 0.36f, 0.28f);
		NightLights = 0.65f;
		break;

	case EOceanMoodPreset::HeavyStormFog:
		SunRot = FRotator(-32.0f, -110.0f, 0.0f);
		SunLux = 2.6f;
		SunColor = FLinearColor(0.68f, 0.76f, 0.84f);
		FogDensity = 0.032f;
		FogColor = FLinearColor(0.18f, 0.24f, 0.29f);
		NightLights = 0.85f;
		break;

	case EOceanMoodPreset::MoonlitNight:
		SunRot = FRotator(-24.0f, 130.0f, 0.0f);
		SunLux = 0.45f;
		SunColor = FLinearColor(0.42f, 0.58f, 0.86f);
		FogDensity = 0.016f;
		FogColor = FLinearColor(0.03f, 0.06f, 0.11f);
		NightLights = 1.0f;
		break;
	}

	if (UWorld* World = GetWorld())
	{
		for (TActorIterator<ADirectionalLight> It(World); It; ++It)
		{
			if (UDirectionalLightComponent* LightComp = Cast<UDirectionalLightComponent>(It->GetLightComponent()))
			{
				It->SetActorRotation(SunRot);
				LightComp->SetIntensity(SunLux);
				LightComp->SetLightColor(SunColor);
				break;
			}
		}

		for (TActorIterator<AExponentialHeightFog> It(World); It; ++It)
		{
			if (UExponentialHeightFogComponent* FogComp = It->GetComponent())
			{
				FogComp->SetFogDensity(FogDensity);
				FogComp->SetFogInscatteringColor(FogColor);
				break;
			}
		}
	}

	SetMaritimeLightsFactor(NightLights);
}

void AResearchShip::SetMaritimeLightsFactor(float Factor)
{
	const float F = FMath::Clamp(Factor, 0.0f, 1.0f);
	const bool bVisible = F > 0.05f;

	auto ApplyLight = [F, bVisible](UPointLightComponent* Light, float MaxIntensity)
	{
		if (Light)
		{
			Light->SetIntensity(MaxIntensity * F);
			Light->SetVisibility(bVisible);
		}
	};

	ApplyLight(PortNavLight, 18000.0f);
	ApplyLight(StarboardNavLight, 18000.0f);
	ApplyLight(MastheadLight, 26000.0f);
	ApplyLight(AftDeckFlood, 65000.0f);
}

float AResearchShip::GetHeadingDegrees() const
{
	float H = FMath::Fmod(HeadingDeg + 360.0f, 360.0f);
	if (H < 0.0f)
	{
		H += 360.0f;
	}
	return H;
}

FString AResearchShip::GetOceanMoodName() const
{
	switch (CurrentMood)
	{
	case EOceanMoodPreset::GoldenMorning:  return TEXT("Golden Morning");
	case EOceanMoodPreset::TropicalNoon:   return TEXT("Tropical Noon");
	case EOceanMoodPreset::DramaticSunset: return TEXT("Dramatic Sunset");
	case EOceanMoodPreset::HeavyStormFog:  return TEXT("Heavy Storm Fog");
	case EOceanMoodPreset::MoonlitNight:   return TEXT("Moonlit Night");
	default:                               return TEXT("Ocean");
	}
}
