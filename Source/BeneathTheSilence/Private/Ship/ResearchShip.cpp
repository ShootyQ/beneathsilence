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
	struct FHullBuoyancyCell
	{
		FVector LocalPosM;      // Position relative to ship hull origin (+X bow, +Y starboard, +Z up)
		float VolumeWeight;     // Normalized share of hull buoyancy volume (sum = 1.0)
		float CellDepthM;       // Vertical depth range of hull cross-section (m)
		bool bIsBowCell;
	};

	// 12-cell hull geometry approximating R/V Savvy's 36.3 m x 8.3 m displacement hull
	// (narrower flared bow, full midships bilges, wide working transom)
	static const FHullBuoyancyCell HullCells[12] = {
		// Bow flare (port & starboard)
		{ FVector( 14.8f, -1.65f, -1.65f), 0.055f, 3.2f, true  },
		{ FVector( 14.8f,  1.65f, -1.65f), 0.055f, 3.2f, true  },
		// Forebody shoulders
		{ FVector(  9.2f, -3.15f, -1.80f), 0.088f, 3.4f, false },
		{ FVector(  9.2f,  3.15f, -1.80f), 0.088f, 3.4f, false },
		// Forward midships
		{ FVector(  3.2f, -3.65f, -1.90f), 0.105f, 3.5f, false },
		{ FVector(  3.2f,  3.65f, -1.90f), 0.105f, 3.5f, false },
		// Aft midships
		{ FVector( -3.2f, -3.70f, -1.90f), 0.105f, 3.5f, false },
		{ FVector( -3.2f,  3.70f, -1.90f), 0.105f, 3.5f, false },
		// Stern quarters
		{ FVector( -9.4f, -3.55f, -1.80f), 0.085f, 3.3f, false },
		{ FVector( -9.4f,  3.55f, -1.80f), 0.085f, 3.3f, false },
		// Transom / A-frame stern
		{ FVector(-14.6f, -3.10f, -1.60f), 0.062f, 3.0f, false },
		{ FVector(-14.6f,  3.10f, -1.60f), 0.062f, 3.0f, false }
	};

	static constexpr float GravityMS2 = 9.81f;
	static constexpr float ReferenceDisplacementTonnes = 380.0f;
	static constexpr float HullLengthM = 36.26f;
	static constexpr float HullBeamM = 8.29f;
	static constexpr float HullDepthM = 6.00f;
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
	CameraBoom->CameraLagSpeed = 4.2f;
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

	ShipPosM = GetActorLocation() * 0.01f;
	ShipQuat = GetActorQuat();
	LinearVelMS = FVector::ZeroVector;
	AngularVelLocalRad = FVector::ZeroVector;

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
	SyncOceanWavesToWorld();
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
	IA_TogglePanel = CreateAction(TEXT("IA_ToggleControlPanel"), EInputActionValueType::Boolean);
	IA_WaveDown = CreateAction(TEXT("IA_WaveScaleDown"), EInputActionValueType::Boolean);
	IA_WaveUp = CreateAction(TEXT("IA_WaveScaleUp"), EInputActionValueType::Boolean);
	IA_SeaState1 = CreateAction(TEXT("IA_SeaState1"), EInputActionValueType::Boolean);
	IA_SeaState2 = CreateAction(TEXT("IA_SeaState2"), EInputActionValueType::Boolean);
	IA_SeaState3 = CreateAction(TEXT("IA_SeaState3"), EInputActionValueType::Boolean);
	IA_SeaState4 = CreateAction(TEXT("IA_SeaState4"), EInputActionValueType::Boolean);
	IA_SeaState5 = CreateAction(TEXT("IA_SeaState5"), EInputActionValueType::Boolean);
	IA_SeaState6 = CreateAction(TEXT("IA_SeaState6"), EInputActionValueType::Boolean);

	auto AddNegatedKey = [this](UInputAction* Action, FKey Key)
	{
		FEnhancedActionKeyMapping& Mapping = RuntimeMappingContext->MapKey(Action, Key);
		Mapping.Modifiers.Add(NewObject<UInputModifierNegate>(RuntimeMappingContext));
	};

	RuntimeMappingContext->MapKey(IA_Throttle, EKeys::W);
	RuntimeMappingContext->MapKey(IA_Throttle, EKeys::Up);
	AddNegatedKey(IA_Throttle, EKeys::S);
	AddNegatedKey(IA_Throttle, EKeys::Down);

	RuntimeMappingContext->MapKey(IA_Steer, EKeys::D);
	RuntimeMappingContext->MapKey(IA_Steer, EKeys::Right);
	AddNegatedKey(IA_Steer, EKeys::A);
	AddNegatedKey(IA_Steer, EKeys::Left);

	RuntimeMappingContext->MapKey(IA_AllStop, EKeys::SpaceBar);
	RuntimeMappingContext->MapKey(IA_OrbitLook, EKeys::Mouse2D);
	RuntimeMappingContext->MapKey(IA_Zoom, EKeys::MouseWheelAxis);
	RuntimeMappingContext->MapKey(IA_CycleMood, EKeys::T);
	RuntimeMappingContext->MapKey(IA_ToggleHud, EKeys::H);
	RuntimeMappingContext->MapKey(IA_TogglePanel, EKeys::Tab);
	RuntimeMappingContext->MapKey(IA_WaveDown, EKeys::LeftBracket);
	RuntimeMappingContext->MapKey(IA_WaveUp, EKeys::RightBracket);

	RuntimeMappingContext->MapKey(IA_SeaState1, EKeys::One);
	RuntimeMappingContext->MapKey(IA_SeaState2, EKeys::Two);
	RuntimeMappingContext->MapKey(IA_SeaState3, EKeys::Three);
	RuntimeMappingContext->MapKey(IA_SeaState4, EKeys::Four);
	RuntimeMappingContext->MapKey(IA_SeaState5, EKeys::Five);
	RuntimeMappingContext->MapKey(IA_SeaState6, EKeys::Six);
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
		EnhancedInput->BindAction(IA_TogglePanel, ETriggerEvent::Started, this, &AResearchShip::OnTogglePanelInput);
		EnhancedInput->BindAction(IA_WaveDown, ETriggerEvent::Started, this, &AResearchShip::OnWaveScaleDownInput);
		EnhancedInput->BindAction(IA_WaveUp, ETriggerEvent::Started, this, &AResearchShip::OnWaveScaleUpInput);

		EnhancedInput->BindAction(IA_SeaState1, ETriggerEvent::Started, this, &AResearchShip::OnSelectSeaStateHotkey<EOceanSeaState::GlassyCalm>);
		EnhancedInput->BindAction(IA_SeaState2, ETriggerEvent::Started, this, &AResearchShip::OnSelectSeaStateHotkey<EOceanSeaState::GentleBreeze>);
		EnhancedInput->BindAction(IA_SeaState3, ETriggerEvent::Started, this, &AResearchShip::OnSelectSeaStateHotkey<EOceanSeaState::OpenOcean>);
		EnhancedInput->BindAction(IA_SeaState4, ETriggerEvent::Started, this, &AResearchShip::OnSelectSeaStateHotkey<EOceanSeaState::RoughSeas>);
		EnhancedInput->BindAction(IA_SeaState5, ETriggerEvent::Started, this, &AResearchShip::OnSelectSeaStateHotkey<EOceanSeaState::AtlanticGale>);
		EnhancedInput->BindAction(IA_SeaState6, ETriggerEvent::Started, this, &AResearchShip::OnSelectSeaStateHotkey<EOceanSeaState::RogueStorm>);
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
	OrbitPitchDeg = FMath::Clamp(OrbitPitchDeg + LookDelta.Y * CameraOrbitSensitivity, -74.0f, -3.0f);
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

void AResearchShip::OnTogglePanelInput()
{
	bControlPanelOpen = !bControlPanelOpen;
}

void AResearchShip::OnWaveScaleDownInput()
{
	SetWaveHeightScale(OceanParams.WaveHeightScale - 0.15f);
}

void AResearchShip::OnWaveScaleUpInput()
{
	SetWaveHeightScale(OceanParams.WaveHeightScale + 0.15f);
}

void AResearchShip::Tick(float DeltaTime)
{
	Super::Tick(DeltaTime);

	if (!bSyncedInitialWaves && FOceanWaveSampler::HasActiveOceanWaterBody(GetWorld()))
	{
		SyncOceanWavesToWorld();
	}

	const float ClampedDt = FMath::Min(DeltaTime, 0.05f);

	if (FMath::Abs(ThrottleInputFrame) > 0.01f)
	{
		Throttle = FMath::Clamp(Throttle + ThrottleInputFrame * ThrottleRate * ClampedDt, -0.50f, 1.0f);
	}
	Rudder = FMath::Lerp(Rudder, SteerInputFrame, FMath::Clamp(RudderResponse * ClampedDt, 0.0f, 1.0f));
	ThrottleInputFrame = 0.0f;
	SteerInputFrame = 0.0f;

	// Sub-stepped 6-DOF rigid-body maritime integration (4 substeps = rock-solid even in 6 m storm rollers)
	constexpr int32 NumSubsteps = 4;
	const float SubDt = ClampedDt / static_cast<float>(NumSubsteps);
	for (int32 Step = 0; Step < NumSubsteps; ++Step)
	{
		StepRigidBodyHydrodynamics(SubDt);
	}

	CurrentBowSlamG = FMath::FInterpTo(CurrentBowSlamG, 0.0f, ClampedDt, 2.8f);
	CameraSlamOffsetCm = FMath::FInterpTo(CameraSlamOffsetCm, 0.0f, ClampedDt, 5.5f);

	// Apply rigid-body transform to Unreal Actor (cm)
	SetActorLocationAndRotation(ShipPosM * 100.0f, ShipQuat);

	const FRotator CurrentRot = ShipQuat.Rotator();
	CurrentPitchDeg = CurrentRot.Pitch;
	CurrentRollDeg = CurrentRot.Roll;
	ForwardSpeedMS = FVector::DotProduct(LinearVelMS, ShipQuat.GetForwardVector());

	UpdateDieselAudio(ClampedDt);

	if (CameraBoom)
	{
		CameraBoom->TargetArmLength = FMath::FInterpTo(CameraBoom->TargetArmLength, TargetArmLengthCm, ClampedDt, 7.5f);
		CameraBoom->SetRelativeLocation(FVector(0.0f, 0.0f, 520.0f + CameraSlamOffsetCm));
		CameraBoom->SetWorldRotation(FRotator(OrbitPitchDeg, OrbitYawDeg, 0.0f));
	}
}

void AResearchShip::StepRigidBodyHydrodynamics(float SubDt)
{
	const UWorld* World = GetWorld();
	if (!World || SubDt <= SMALL_NUMBER)
	{
		return;
	}

	const float MassKg = FMath::Clamp(VesselMassTonnes, 100.0f, 1500.0f) * 1000.0f;
	const float RefMassKg = ReferenceDisplacementTonnes * 1000.0f;

	// Rotational inertia tensor (kg * m^2) including hydrodynamic added mass
	const float InertiaRoll = MassKg * (HullBeamM * HullBeamM + HullDepthM * HullDepthM) / 12.0f * 1.65f;
	const float InertiaPitch = MassKg * (HullLengthM * HullLengthM + HullDepthM * HullDepthM) / 12.0f * 1.85f;
	const float InertiaYaw = MassKg * (HullLengthM * HullLengthM + HullBeamM * HullBeamM) / 12.0f * 1.55f;

	// Low center of gravity (weighted keel ballast below hull origin)
	const FVector CoGLocalM(0.0f, 0.0f, -1.55f * FMath::Clamp(KeelStability, 0.35f, 2.5f));

	FVector TotalForceWorld(0.0f, 0.0f, -MassKg * GravityMS2); // True vessel weight!
	FVector TotalTorqueLocal = FVector::ZeroVector;

	// Total equilibrium buoyancy calibrated to ReferenceDisplacementTonnes at half cell depth,
	// so changing VesselMassTonnes genuinely changes hull draft, sink depth, and inertia!
	const float FullHullBuoyancyN = RefMassKg * GravityMS2 * 2.15f;

	float SubmergedWeightSum = 0.0f;
	bool bAnyWaterPlugin = false;
	bool bBowSubmergedNow = false;
	float BowDownwardEntrySpeed = 0.0f;

	for (const FHullBuoyancyCell& Cell : HullCells)
	{
		const FVector CellWorldM = ShipPosM + ShipQuat.RotateVector(Cell.LocalPosM);
		const FOceanWaveSampler::FSampleResult WaveSample = FOceanWaveSampler::SampleSurfaceHeight(World, CellWorldM * 100.0f, OceanParams);
		bAnyWaterPlugin = bAnyWaterPlugin || WaveSample.bFromWaterPlugin;

		const float WaterZM = WaveSample.SurfaceZ * 0.01f;
		const float SubmersionM = WaterZM - CellWorldM.Z;

		if (SubmersionM <= 0.0f)
		{
			continue; // Cell is airborne over a steep wave trough -> zero buoyancy, gravity pulls it down!
		}

		// Smooth flare reserve buoyancy when deeply buried under steep storm crests
		const float SubFraction = FMath::Clamp(SubmersionM / FMath::Max(Cell.CellDepthM, 0.5f), 0.0f, 1.45f);
		SubmergedWeightSum += Cell.VolumeWeight * FMath::Min(SubFraction, 1.0f);

		// 1. Archimedes upward buoyant force
		const float BuoyancyN = FullHullBuoyancyN * Cell.VolumeWeight * SubFraction;
		FVector CellForceWorld(0.0f, 0.0f, BuoyancyN);

		// 2. Point velocity of this hull section relative to ocean water
		const FVector LeverLocal = Cell.LocalPosM - CoGLocalM;
		const FVector LocalPointVel = ShipQuat.UnrotateVector(LinearVelMS) + FVector::CrossProduct(AngularVelLocalRad, LeverLocal);

		if (Cell.bIsBowCell)
		{
			bBowSubmergedNow = true;
			if (LocalPointVel.Z < -BowDownwardEntrySpeed)
			{
				BowDownwardEntrySpeed = -LocalPointVel.Z;
			}
		}

		// 3. Directional hydrodynamic drag (low surge drag, high lateral keel drag, strong vertical wave radiation damping)
		const float DragScale = Cell.VolumeWeight * FMath::Clamp(SubFraction, 0.15f, 1.25f) * (MassKg / RefMassKg);
		const float DragX = -(24000.0f * LocalPointVel.X + 4600.0f * LocalPointVel.X * FMath::Abs(LocalPointVel.X)) * DragScale;
		const float DragY = -(195000.0f * LocalPointVel.Y + 42000.0f * LocalPointVel.Y * FMath::Abs(LocalPointVel.Y)) * DragScale;

		// Asymmetric vertical slam resistance (water resists downward entry harder than rising)
		const float SlamBoost = (LocalPointVel.Z < 0.0f) ? 1.45f : 1.0f;
		const float DragZ = -(210000.0f * LocalPointVel.Z + 52000.0f * LocalPointVel.Z * FMath::Abs(LocalPointVel.Z)) * DragScale * SlamBoost;

		const FVector CellDragWorld = ShipQuat.RotateVector(FVector(DragX, DragY, DragZ));
		CellForceWorld += CellDragWorld;

		TotalForceWorld += CellForceWorld;

		const FVector CellForceLocal = ShipQuat.UnrotateVector(CellForceWorld);
		TotalTorqueLocal += FVector::CrossProduct(LeverLocal, CellForceLocal);
	}

	bLastSampleFromWaterPlugin = bAnyWaterPlugin;
	SubmergedHullFraction = FMath::Clamp(SubmergedWeightSum, 0.0f, 1.0f);

	// Detect bow re-entry wave slam!
	if (bBowWasAirborne && bBowSubmergedNow && BowDownwardEntrySpeed > 1.25f)
	{
		const float SlamG = FMath::Clamp((BowDownwardEntrySpeed - 1.1f) * 0.28f, 0.0f, 1.85f);
		if (SlamG > CurrentBowSlamG)
		{
			CurrentBowSlamG = SlamG;
			CameraSlamOffsetCm = -SlamG * 85.0f;
		}
	}
	bBowWasAirborne = !bBowSubmergedNow;

	// 4. Hydrostatic Metacentric Righting Moment (heavy weighted keel prevents capsizing & sets realistic roll period)
	const FVector LocalUpOfWorld = ShipQuat.UnrotateVector(FVector::UpVector);
	const float RollTiltSin = FMath::Clamp(-LocalUpOfWorld.Y, -1.0f, 1.0f);
	const float PitchTiltSin = FMath::Clamp(LocalUpOfWorld.X, -1.0f, 1.0f);
	const float RightingScale = MassKg * GravityMS2 * FMath::Clamp(KeelStability, 0.35f, 2.5f);

	TotalTorqueLocal.X += -RollTiltSin * RightingScale * 1.85f - AngularVelLocalRad.X * InertiaRoll * 1.05f;
	TotalTorqueLocal.Y += -PitchTiltSin * RightingScale * 3.20f - AngularVelLocalRad.Y * InertiaPitch * 1.25f;
	TotalTorqueLocal.Z += -AngularVelLocalRad.Z * InertiaYaw * 1.65f;

	// 5. Main Diesel Propeller Thrust (applied below CoG at stern -> subtle authentic squat/trim under power)
	const float ThrustN = (Throttle >= 0.0f)
		? (Throttle * MaxAheadThrustKN * 1000.0f)
		: (Throttle * MaxAsternThrustKN * 1000.0f);

	const float PropSubmersion = FMath::Clamp(SubmergedHullFraction * 1.4f, 0.15f, 1.0f);
	const FVector ThrustLocal(ThrustN * PropSubmersion, 0.0f, 0.0f);
	const FVector PropArmLocal = FVector(-15.0f, 0.0f, -1.4f) - CoGLocalM;
	TotalForceWorld += ShipQuat.RotateVector(ThrustLocal);
	TotalTorqueLocal += FVector::CrossProduct(PropArmLocal, ThrustLocal) * 0.25f;

	// 6. Rudder Hydrodynamic Torque & Turn Heel (stronger underway, mild bow-thruster authority at zero speed)
	const FVector LocalVel = ShipQuat.UnrotateVector(LinearVelMS);
	const float FlowSpeed = FMath::Abs(LocalVel.X);
	const float TurnAuthority = FMath::Lerp(0.32f, 1.0f, FMath::Clamp(FlowSpeed / 6.5f, 0.0f, 1.0f));
	const float SteerSign = (LocalVel.X < -0.35f) ? -1.0f : 1.0f;

	const float RudderTorqueZ = Rudder * SteerSign * TurnAuthority * (MassKg * 26.0f);
	TotalTorqueLocal.Z += RudderTorqueZ;

	// Realistic dynamic turn heel from rudder + keel lateral resistance below CoG
	const float TurnHeelTorqueX = -Rudder * FMath::Clamp(FlowSpeed / 8.0f, 0.0f, 1.0f) * (MassKg * 6.5f);
	TotalTorqueLocal.X += TurnHeelTorqueX;

	// 7. Semi-implicit Euler integration (6-DOF linear + angular)
	const FVector LinearAcc = TotalForceWorld / MassKg;
	LinearVelMS += LinearAcc * SubDt;
	LinearVelMS.X = FMath::Clamp(LinearVelMS.X, -22.0f, 22.0f);
	LinearVelMS.Y = FMath::Clamp(LinearVelMS.Y, -22.0f, 22.0f);
	LinearVelMS.Z = FMath::Clamp(LinearVelMS.Z, -14.0f, 14.0f);
	ShipPosM += LinearVelMS * SubDt;

	AngularVelLocalRad.X = FMath::Clamp(AngularVelLocalRad.X + (TotalTorqueLocal.X / InertiaRoll) * SubDt, -1.6f, 1.6f);
	AngularVelLocalRad.Y = FMath::Clamp(AngularVelLocalRad.Y + (TotalTorqueLocal.Y / InertiaPitch) * SubDt, -1.2f, 1.2f);
	AngularVelLocalRad.Z = FMath::Clamp(AngularVelLocalRad.Z + (TotalTorqueLocal.Z / InertiaYaw) * SubDt, -1.0f, 1.0f);

	const FVector DeltaAngleLocal = AngularVelLocalRad * SubDt;
	const float AngleMag = DeltaAngleLocal.Size();
	if (AngleMag > SMALL_NUMBER)
	{
		const FQuat LocalDeltaQuat(DeltaAngleLocal / AngleMag, AngleMag);
		ShipQuat = (ShipQuat * LocalDeltaQuat).GetNormalized();
	}

	// Safety guard against non-finite numbers or extreme capsize
	if (!ShipPosM.ContainsNaN() && !ShipQuat.ContainsNaN())
	{
		FRotator SafeRot = ShipQuat.Rotator();
		SafeRot.Pitch = FMath::Clamp(SafeRot.Pitch, -32.0f, 32.0f);
		SafeRot.Roll = FMath::Clamp(SafeRot.Roll, -38.0f, 38.0f);
		ShipQuat = SafeRot.Quaternion();
	}
	else
	{
		ShipPosM.Z = 0.0f;
		LinearVelMS = FVector::ZeroVector;
		AngularVelLocalRad = FVector::ZeroVector;
		ShipQuat = FQuat::Identity;
	}
}

void AResearchShip::UpdateDieselAudio(float DeltaTime)
{
	if (!DieselAudioComponent || !DieselAudioComponent->IsPlaying())
	{
		return;
	}

	const float LoadFactor = FMath::Clamp(FMath::Max(FMath::Abs(Throttle), FMath::Abs(ForwardSpeedMS) / 8.5f), 0.0f, 1.0f);
	const float DistanceRatio = FMath::Clamp((CameraBoom ? CameraBoom->TargetArmLength : 4600.0f) / MaxCameraDistanceCm, 0.0f, 1.0f);

	const float TargetPitch = FMath::Lerp(0.86f, 1.32f, LoadFactor);
	const float TargetVolume = FMath::Lerp(0.50f, 0.96f, LoadFactor) * FMath::Lerp(1.0f, 0.42f, DistanceRatio);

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

void AResearchShip::SyncOceanWavesToWorld()
{
	if (FOceanWaveSampler::ApplyLiveOceanWaves(GetWorld(), OceanParams))
	{
		bSyncedInitialWaves = true;
	}
}

void AResearchShip::SetSeaState(EOceanSeaState NewSeaState)
{
	OceanParams.SeaState = NewSeaState;
	SyncOceanWavesToWorld();
}

void AResearchShip::SetWaveHeightScale(float NewScale)
{
	OceanParams.WaveHeightScale = FMath::Clamp(NewScale, 0.20f, 2.50f);
	SyncOceanWavesToWorld();
}

void AResearchShip::SetWindDirectionDeg(float NewWindDeg)
{
	OceanParams.WindDirectionDeg = FMath::Fmod(NewWindDeg + 360.0f, 360.0f);
	SyncOceanWavesToWorld();
}

void AResearchShip::SetVesselMassTonnes(float NewMassTonnes)
{
	VesselMassTonnes = FMath::Clamp(NewMassTonnes, 100.0f, 1200.0f);
}

void AResearchShip::SetKeelStability(float NewStability)
{
	KeelStability = FMath::Clamp(NewStability, 0.35f, 2.50f);
}

void AResearchShip::SetWaterlineOffsetCm(float NewOffsetCm)
{
	WaterlineOffsetCm = FMath::Clamp(NewOffsetCm, -600.0f, 600.0f);
	if (ModelPivot)
	{
		ModelPivot->SetRelativeLocation(FVector(0.0f, 0.0f, WaterlineOffsetCm));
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

	switch (Preset)
	{
	case EOceanMoodPreset::GoldenMorning:
		CurrentSunElevationDeg = 22.0f;
		CurrentSunYawDeg = -50.0f;
		CurrentSunIntensity = 9.5f;
		CurrentSunColor = FLinearColor(1.0f, 0.91f, 0.78f);
		CurrentFogDensity = 0.007f;
		CurrentFogColor = FLinearColor(0.42f, 0.55f, 0.66f);
		break;

	case EOceanMoodPreset::TropicalNoon:
		CurrentSunElevationDeg = 64.0f;
		CurrentSunYawDeg = -35.0f;
		CurrentSunIntensity = 12.0f;
		CurrentSunColor = FLinearColor(1.0f, 0.98f, 0.94f);
		CurrentFogDensity = 0.0035f;
		CurrentFogColor = FLinearColor(0.34f, 0.58f, 0.75f);
		break;

	case EOceanMoodPreset::DramaticSunset:
		CurrentSunElevationDeg = 7.5f;
		CurrentSunYawDeg = -72.0f;
		CurrentSunIntensity = 6.5f;
		CurrentSunColor = FLinearColor(1.0f, 0.58f, 0.30f);
		CurrentFogDensity = 0.012f;
		CurrentFogColor = FLinearColor(0.54f, 0.36f, 0.28f);
		break;

	case EOceanMoodPreset::HeavyStormFog:
		CurrentSunElevationDeg = 28.0f;
		CurrentSunYawDeg = -110.0f;
		CurrentSunIntensity = 2.6f;
		CurrentSunColor = FLinearColor(0.68f, 0.76f, 0.84f);
		CurrentFogDensity = 0.036f;
		CurrentFogColor = FLinearColor(0.18f, 0.24f, 0.29f);
		break;

	case EOceanMoodPreset::MoonlitNight:
		CurrentSunElevationDeg = 20.0f;
		CurrentSunYawDeg = 130.0f;
		CurrentSunIntensity = 0.45f;
		CurrentSunColor = FLinearColor(0.42f, 0.58f, 0.86f);
		CurrentFogDensity = 0.018f;
		CurrentFogColor = FLinearColor(0.03f, 0.06f, 0.11f);
		break;
	}

	ApplySunAndFogToWorld();
}

void AResearchShip::SetFogDensity(float NewFogDensity)
{
	CurrentFogDensity = FMath::Clamp(NewFogDensity, 0.0005f, 0.080f);
	ApplySunAndFogToWorld();
}

void AResearchShip::SetSunElevationDeg(float NewElevationDeg)
{
	CurrentSunElevationDeg = FMath::Clamp(NewElevationDeg, 1.5f, 82.0f);
	ApplySunAndFogToWorld();
}

void AResearchShip::ApplySunAndFogToWorld()
{
	if (UWorld* World = GetWorld())
	{
		for (TActorIterator<ADirectionalLight> It(World); It; ++It)
		{
			if (UDirectionalLightComponent* LightComp = Cast<UDirectionalLightComponent>(It->GetLightComponent()))
			{
				It->SetActorRotation(FRotator(-CurrentSunElevationDeg, CurrentSunYawDeg, 0.0f));
				LightComp->SetIntensity(CurrentSunIntensity);
				LightComp->SetLightColor(CurrentSunColor);
				break;
			}
		}

		for (TActorIterator<AExponentialHeightFog> It(World); It; ++It)
		{
			if (UExponentialHeightFogComponent* FogComp = It->GetComponent())
			{
				FogComp->SetFogDensity(CurrentFogDensity);
				FogComp->SetFogInscatteringColor(CurrentFogColor);
				break;
			}
		}
	}

	// Automatically ignite maritime nav & deck floodlights during night, heavy fog, or low sunset
	float NightFactor = 0.0f;
	if (CurrentMood == EOceanMoodPreset::MoonlitNight)
	{
		NightFactor = 1.0f;
	}
	else if (CurrentMood == EOceanMoodPreset::HeavyStormFog || CurrentFogDensity > 0.025f)
	{
		NightFactor = 0.85f;
	}
	else if (CurrentSunElevationDeg < 14.0f)
	{
		NightFactor = FMath::Clamp((14.0f - CurrentSunElevationDeg) / 10.0f, 0.0f, 0.85f);
	}
	SetMaritimeLightsFactor(NightFactor);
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
	float H = FMath::Fmod(ShipQuat.Rotator().Yaw + 360.0f, 360.0f);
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
