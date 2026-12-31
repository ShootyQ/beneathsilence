#include "Ship/ResearchShip.h"

#include "Ocean/OceanWaveSampler.h"
#include "Ocean/SeabedQuery.h"
#include "Submarine/SubmarinePawn.h"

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

	static const FHullBuoyancyCell HullCells[12] = {
		{ FVector( 14.8f, -1.65f, -1.65f), 0.055f, 3.2f, true  },
		{ FVector( 14.8f,  1.65f, -1.65f), 0.055f, 3.2f, true  },
		{ FVector(  9.2f, -3.15f, -1.80f), 0.088f, 3.4f, false },
		{ FVector(  9.2f,  3.15f, -1.80f), 0.088f, 3.4f, false },
		{ FVector(  3.2f, -3.65f, -1.90f), 0.105f, 3.5f, false },
		{ FVector(  3.2f,  3.65f, -1.90f), 0.105f, 3.5f, false },
		{ FVector( -3.2f, -3.70f, -1.90f), 0.105f, 3.5f, false },
		{ FVector( -3.2f,  3.70f, -1.90f), 0.105f, 3.5f, false },
		{ FVector( -9.4f, -3.55f, -1.80f), 0.085f, 3.3f, false },
		{ FVector( -9.4f,  3.55f, -1.80f), 0.085f, 3.3f, false },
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

	// Horizon-stabilized world-space camera boom: completely decoupled from ship pitch, roll & wave slams!
	CameraBoom = CreateDefaultSubobject<USpringArmComponent>(TEXT("CameraBoom"));
	CameraBoom->SetupAttachment(RootPivot);
	CameraBoom->SetUsingAbsoluteLocation(true);
	CameraBoom->SetUsingAbsoluteRotation(true);
	CameraBoom->TargetArmLength = TargetArmLengthCm;
	CameraBoom->bDoCollisionTest = false;
	CameraBoom->bUsePawnControlRotation = false;
	CameraBoom->bInheritPitch = false;
	CameraBoom->bInheritRoll = false;
	CameraBoom->bInheritYaw = false;
	CameraBoom->bEnableCameraLag = false;
	CameraBoom->bEnableCameraRotationLag = false;

	OrbitCamera = CreateDefaultSubobject<UCameraComponent>(TEXT("OrbitCamera"));
	OrbitCamera->SetupAttachment(CameraBoom, USpringArmComponent::SocketName);
	OrbitCamera->FieldOfView = 58.0f;

	CameraOrbitSensitivity = 1.25f;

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

	BeneathSeabed::Gather(GetWorld(),ShoreTiles);
	ShipPosM = GetActorLocation() * 0.01f;
	ShipQuat = GetActorQuat();
	LinearVelMS = FVector::ZeroVector;
	AngularVelLocalRad = FVector::ZeroVector;

	StabilizedCameraAnchorCm = FVector(GetActorLocation().X, GetActorLocation().Y, GetActorLocation().Z + 460.0f);
	CurrentOrbitYawDeg = TargetOrbitYawDeg;
	CurrentOrbitPitchDeg = TargetOrbitPitchDeg;

	if (ModelPivot)
	{
		ModelPivot->SetRelativeLocation(FVector(0.0f, 0.0f, WaterlineOffsetCm));
		ModelPivot->SetRelativeRotation(FRotator(0.0f, MeshYawOffsetDeg, 0.0f));
	}

	if (CameraBoom)
	{
		CameraBoom->SetUsingAbsoluteLocation(true);
		CameraBoom->SetUsingAbsoluteRotation(true);
		CameraBoom->SetWorldLocation(StabilizedCameraAnchorCm);
		CameraBoom->SetWorldRotation(FRotator(CurrentOrbitPitchDeg, CurrentOrbitYawDeg, 0.0f));
		CameraBoom->TargetArmLength = TargetArmLengthCm;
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

void AResearchShip::PossessedBy(AController* NewController)
{
	Super::PossessedBy(NewController);
	RegisterInputContext();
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
	IA_LaunchSub = CreateAction(TEXT("IA_LaunchSubmarine"), EInputActionValueType::Boolean);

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
	RuntimeMappingContext->MapKey(IA_LaunchSub, EKeys::F9);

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
				InputSubsystem->ClearAllMappings();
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
		EnhancedInput->BindAction(IA_LaunchSub, ETriggerEvent::Started, this, &AResearchShip::LaunchSubmarine);

		EnhancedInput->BindAction(IA_SeaState1, ETriggerEvent::Started, this, &AResearchShip::OnSelectSeaStateHotkey<EOceanSeaState::GlassyCalm>);
		EnhancedInput->BindAction(IA_SeaState2, ETriggerEvent::Started, this, &AResearchShip::OnSelectSeaStateHotkey<EOceanSeaState::GentleBreeze>);
		EnhancedInput->BindAction(IA_SeaState3, ETriggerEvent::Started, this, &AResearchShip::OnSelectSeaStateHotkey<EOceanSeaState::OpenOcean>);
		EnhancedInput->BindAction(IA_SeaState4, ETriggerEvent::Started, this, &AResearchShip::OnSelectSeaStateHotkey<EOceanSeaState::RoughSeas>);
		EnhancedInput->BindAction(IA_SeaState5, ETriggerEvent::Started, this, &AResearchShip::OnSelectSeaStateHotkey<EOceanSeaState::AtlanticGale>);
		EnhancedInput->BindAction(IA_SeaState6, ETriggerEvent::Started, this, &AResearchShip::OnSelectSeaStateHotkey<EOceanSeaState::RogueStorm>);
	}
}

void AResearchShip::LaunchSubmarine()
{
	UWorld* World = GetWorld();
	APlayerController* PC = Cast<APlayerController>(GetController());
	if (!World || !PC)
	{
		return;
	}

	// Bring ship to a gentle station-keeping idle during sub operations
	Throttle = 0.0f;
	Rudder = 0.0f;

	// Compute launch point 23 m astern of R/V Savvy's stern A-frame, 4.2 m above current sea level
	const FRotator FlatYaw(0.0f, ShipQuat.Rotator().Yaw, 0.0f);
	const FVector ForwardXY = FlatYaw.Vector();
	const FVector SternDropXY = GetActorLocation() - ForwardXY * 2300.0f;
	const FOceanWaveSampler::FSampleResult WaveSample = FOceanWaveSampler::SampleSurfaceHeight(World, SternDropXY, OceanParams);
	const FVector StartLocation(SternDropXY.X, SternDropXY.Y, WaveSample.SurfaceZ + 420.0f);
	const FVector WaterTargetLocation(SternDropXY.X, SternDropXY.Y, WaveSample.SurfaceZ + 118.0f);

	// Sub faces away from stern so pilot looks out over open ocean (and can turn back to see R/V Savvy!)
	const FRotator LaunchYaw(0.0f, FRotator::NormalizeAxis(FlatYaw.Yaw + 180.0f), 0.0f);

	ASubmarinePawn* Sub = SpawnedSubmarine.Get();
	if (!Sub || !IsValid(Sub))
	{
		FActorSpawnParameters SpawnParams;
		SpawnParams.SpawnCollisionHandlingOverride = ESpawnActorCollisionHandlingMethod::AlwaysSpawn;
		Sub = World->SpawnActor<ASubmarinePawn>(ASubmarinePawn::StaticClass(), StartLocation, LaunchYaw, SpawnParams);
		SpawnedSubmarine = Sub;
	}

	if (Sub)
	{
		Sub->BeginSternLaunch(this, StartLocation, WaterTargetLocation, LaunchYaw);
		PC->Possess(Sub);
	}
}

void AResearchShip::OnSubmarineRecovered()
{
	RestoreSurfaceAtmosphere();
}

void AResearchShip::RestoreSurfaceAtmosphere()
{
	ApplySunAndFogToWorld();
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
	TargetOrbitYawDeg = FRotator::NormalizeAxis(TargetOrbitYawDeg + LookDelta.X * CameraOrbitSensitivity);
	TargetOrbitPitchDeg = FMath::Clamp(TargetOrbitPitchDeg + LookDelta.Y * CameraOrbitSensitivity, -70.0f, -4.5f);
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

	// Only accept helm input while player is aboard R/V Savvy
	if (IsPlayerControlled())
	{
		if (FMath::Abs(ThrottleInputFrame) > 0.01f)
		{
			Throttle = FMath::Clamp(Throttle + ThrottleInputFrame * ThrottleRate * ClampedDt, -0.50f, 1.0f);
		}
		Rudder = FMath::Lerp(Rudder, SteerInputFrame, FMath::Clamp(RudderResponse * ClampedDt, 0.0f, 1.0f));
	}
	else
	{
		Throttle = FMath::FInterpTo(Throttle, 0.0f, ClampedDt, 1.5f);
		Rudder = FMath::FInterpTo(Rudder, 0.0f, ClampedDt, 2.0f);
	}
	ThrottleInputFrame = 0.0f;
	SteerInputFrame = 0.0f;

	const FVector PreviousPosM = ShipPosM;
	const FQuat PreviousQuat = ShipQuat;
	constexpr int32 NumSubsteps = 4;
	const float SubDt = ClampedDt / static_cast<float>(NumSubsteps);
	for (int32 Step = 0; Step < NumSubsteps; ++Step)
	{
		StepRigidBodyHydrodynamics(SubDt);
	}

	// A horizontal grounding guard for the new islands; stop the ship before
	// the hull gets into water shallower than its approximate 4 m draft.
	if (!ShoreTiles.IsEmpty())
	{
		const FVector Bow = ShipQuat.GetForwardVector().GetSafeNormal2D();
		const FVector Side = ShipQuat.RotateVector(FVector::RightVector).GetSafeNormal2D();
		const FVector Center=ShipPosM*100.0;
		const FVector Points[]={Center,Center+Bow*1700,Center-Bow*1700,Center+Side*400,Center-Side*400};
		for (const FVector& Point:Points)
		{
			float FloorZ=0;
			if (BeneathSeabed::Sample(ShoreTiles,Point,FloorZ) && FloorZ>-420.0f)
			{
				ShipPosM.X=PreviousPosM.X; ShipPosM.Y=PreviousPosM.Y;
				LinearVelMS.X=0; LinearVelMS.Y=0;
				ShipQuat=PreviousQuat;
				break;
			}
		}
	}

	CurrentBowSlamG = FMath::FInterpTo(CurrentBowSlamG, 0.0f, ClampedDt, 2.8f);

	const FVector NewWorldLocCm = ShipPosM * 100.0f;
	SetActorLocationAndRotation(NewWorldLocCm, ShipQuat);

	const FRotator CurrentRot = ShipQuat.Rotator();
	CurrentPitchDeg = CurrentRot.Pitch;
	CurrentRollDeg = CurrentRot.Roll;
	ForwardSpeedMS = FVector::DotProduct(LinearVelMS, ShipQuat.GetForwardVector());

	UpdateDieselAudio(ClampedDt);

	// Horizon-stabilized cinema camera:
	// Tracks ship X/Y smoothly and uses ultra-gentle low-pass mean height on Z so the horizon
	// stays rock-steady while R/V Savvy pitches, rolls, and plunges dramatically in front of you!
	if (CameraBoom)
	{
		StabilizedCameraAnchorCm.X = FMath::FInterpTo(StabilizedCameraAnchorCm.X, NewWorldLocCm.X, ClampedDt, 5.5f);
		StabilizedCameraAnchorCm.Y = FMath::FInterpTo(StabilizedCameraAnchorCm.Y, NewWorldLocCm.Y, ClampedDt, 5.5f);
		const float TargetMeanZCm = FMath::Clamp(NewWorldLocCm.Z * 0.28f, -120.0f, 220.0f) + 460.0f;
		StabilizedCameraAnchorCm.Z = FMath::FInterpTo(StabilizedCameraAnchorCm.Z, TargetMeanZCm, ClampedDt, 0.90f);

		const float YawDelta = FMath::FindDeltaAngleDegrees(CurrentOrbitYawDeg, TargetOrbitYawDeg);
		CurrentOrbitYawDeg = FRotator::NormalizeAxis(CurrentOrbitYawDeg + YawDelta * FMath::Clamp(ClampedDt * 9.0f, 0.0f, 1.0f));
		CurrentOrbitPitchDeg = FMath::FInterpTo(CurrentOrbitPitchDeg, TargetOrbitPitchDeg, ClampedDt, 9.0f);

		CameraBoom->SetWorldLocation(StabilizedCameraAnchorCm);
		CameraBoom->SetWorldRotation(FRotator(CurrentOrbitPitchDeg, CurrentOrbitYawDeg, 0.0f));
		CameraBoom->TargetArmLength = FMath::FInterpTo(CameraBoom->TargetArmLength, TargetArmLengthCm, ClampedDt, 7.0f);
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

	const float InertiaRoll = MassKg * (HullBeamM * HullBeamM + HullDepthM * HullDepthM) / 12.0f * 1.65f;
	const float InertiaPitch = MassKg * (HullLengthM * HullLengthM + HullDepthM * HullDepthM) / 12.0f * 1.85f;
	const float InertiaYaw = MassKg * (HullLengthM * HullLengthM + HullBeamM * HullBeamM) / 12.0f * 1.55f;

	const FVector CoGLocalM(0.0f, 0.0f, -1.55f * FMath::Clamp(KeelStability, 0.35f, 2.5f));

	FVector TotalForceWorld(0.0f, 0.0f, -MassKg * GravityMS2);
	FVector TotalTorqueLocal = FVector::ZeroVector;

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
			continue;
		}

		const float SubFraction = FMath::Clamp(SubmersionM / FMath::Max(Cell.CellDepthM, 0.5f), 0.0f, 1.45f);
		SubmergedWeightSum += Cell.VolumeWeight * FMath::Min(SubFraction, 1.0f);

		const float BuoyancyN = FullHullBuoyancyN * Cell.VolumeWeight * SubFraction;
		FVector CellForceWorld(0.0f, 0.0f, BuoyancyN);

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

		const float DragScale = Cell.VolumeWeight * FMath::Clamp(SubFraction, 0.15f, 1.25f) * (MassKg / RefMassKg);
		const float DragX = -(24000.0f * LocalPointVel.X + 4600.0f * LocalPointVel.X * FMath::Abs(LocalPointVel.X)) * DragScale;
		const float DragY = -(195000.0f * LocalPointVel.Y + 42000.0f * LocalPointVel.Y * FMath::Abs(LocalPointVel.Y)) * DragScale;

		const float SlamBoost = (LocalPointVel.Z < 0.0f) ? 1.45f : 1.0f;
		const float DragZ = -(210000.0f * LocalPointVel.Z + 52000.0f * LocalPointVel.Z * FMath::Abs(LocalPointVel.Z)) * DragScale * SlamBoost;

		CellForceWorld += ShipQuat.RotateVector(FVector(DragX, DragY, DragZ));
		TotalForceWorld += CellForceWorld;

		const FVector CellForceLocal = ShipQuat.UnrotateVector(CellForceWorld);
		TotalTorqueLocal += FVector::CrossProduct(LeverLocal, CellForceLocal);
	}

	bLastSampleFromWaterPlugin = bAnyWaterPlugin;
	SubmergedHullFraction = FMath::Clamp(SubmergedWeightSum, 0.0f, 1.0f);

	if (bBowWasAirborne && bBowSubmergedNow && BowDownwardEntrySpeed > 1.25f)
	{
		const float SlamG = FMath::Clamp((BowDownwardEntrySpeed - 1.1f) * 0.28f, 0.0f, 1.85f);
		if (SlamG > CurrentBowSlamG)
		{
			CurrentBowSlamG = SlamG;
		}
	}
	bBowWasAirborne = !bBowSubmergedNow;

	const FVector LocalUpOfWorld = ShipQuat.UnrotateVector(FVector::UpVector);
	const float RollTiltSin = FMath::Clamp(-LocalUpOfWorld.Y, -1.0f, 1.0f);
	const float PitchTiltSin = FMath::Clamp(LocalUpOfWorld.X, -1.0f, 1.0f);
	const float RightingScale = MassKg * GravityMS2 * FMath::Clamp(KeelStability, 0.35f, 2.5f);

	TotalTorqueLocal.X += -RollTiltSin * RightingScale * 1.85f - AngularVelLocalRad.X * InertiaRoll * 1.05f;
	TotalTorqueLocal.Y += -PitchTiltSin * RightingScale * 3.20f - AngularVelLocalRad.Y * InertiaPitch * 1.25f;
	TotalTorqueLocal.Z += -AngularVelLocalRad.Z * InertiaYaw * 1.65f;

	const float ThrustN = (Throttle >= 0.0f)
		? (Throttle * MaxAheadThrustKN * 1000.0f)
		: (Throttle * MaxAsternThrustKN * 1000.0f);

	const float PropSubmersion = FMath::Clamp(SubmergedHullFraction * 1.4f, 0.15f, 1.0f);
	const FVector ThrustLocal(ThrustN * PropSubmersion, 0.0f, 0.0f);
	const FVector PropArmLocal = FVector(-15.0f, 0.0f, -1.4f) - CoGLocalM;
	TotalForceWorld += ShipQuat.RotateVector(ThrustLocal);
	TotalTorqueLocal += FVector::CrossProduct(PropArmLocal, ThrustLocal) * 0.25f;

	const FVector LocalVel = ShipQuat.UnrotateVector(LinearVelMS);
	const float FlowSpeed = FMath::Abs(LocalVel.X);
	const float TurnAuthority = FMath::Lerp(0.32f, 1.0f, FMath::Clamp(FlowSpeed / 6.5f, 0.0f, 1.0f));
	const float SteerSign = (LocalVel.X < -0.35f) ? -1.0f : 1.0f;

	TotalTorqueLocal.Z += Rudder * SteerSign * TurnAuthority * (MassKg * 26.0f);
	TotalTorqueLocal.X += -Rudder * FMath::Clamp(FlowSpeed / 8.0f, 0.0f, 1.0f) * (MassKg * 6.5f);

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

	// Fade diesel engine smoothly down when player dives inside the submarine
	float SubAttenuation = 1.0f;
	if (!IsPlayerControlled())
	{
		if (const ASubmarinePawn* Sub = SpawnedSubmarine.Get())
		{
			const float SubDepthM = Sub->GetDepthMeters();
			const float DistM = FVector::Dist(GetActorLocation(), Sub->GetActorLocation()) * 0.01f;
			const float DepthFade = FMath::Clamp(1.0f - SubDepthM / 7.5f, 0.0f, 1.0f);
			const float DistFade = FMath::Clamp(1.0f - DistM / 180.0f, 0.0f, 1.0f);
			SubAttenuation = 0.35f * DepthFade * DistFade;
		}
		else
		{
			SubAttenuation = 0.0f;
		}
	}

	const float LoadFactor = FMath::Clamp(FMath::Max(FMath::Abs(Throttle), FMath::Abs(ForwardSpeedMS) / 8.5f), 0.0f, 1.0f);
	const float DistanceRatio = FMath::Clamp((CameraBoom ? CameraBoom->TargetArmLength : 4600.0f) / MaxCameraDistanceCm, 0.0f, 1.0f);

	const float TargetPitch = FMath::Lerp(0.86f, 1.32f, LoadFactor);
	const float TargetVolume = FMath::Lerp(0.50f, 0.96f, LoadFactor) * FMath::Lerp(1.0f, 0.42f, DistanceRatio) * SubAttenuation;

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
				// The world sun owns water/translucency/forward shading; fish fill stays secondary.
				LightComp->SetForwardShadingPriority(10);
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
