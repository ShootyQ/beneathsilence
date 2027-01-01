#include "Ship/ResearchShip.h"

#include "Ocean/OceanWaveSampler.h"
#include "Ocean/SeabedQuery.h"
#include "Submarine/SubmarinePawn.h"

#include "Camera/CameraComponent.h"
#include "Camera/PlayerCameraManager.h"
#include "Components/AudioComponent.h"
#include "Components/DirectionalLightComponent.h"
#include "Components/ExponentialHeightFogComponent.h"
#include "Components/InstancedStaticMeshComponent.h"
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
#include "Materials/MaterialInstanceDynamic.h"
#include "Materials/MaterialInterface.h"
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

	static constexpr int32 HullCollarPatchCount = 24;
	static constexpr int32 WakeTrailPatchCount = 112;
	static constexpr int32 TotalWakePatchCount = HullCollarPatchCount + WakeTrailPatchCount;
	static constexpr int32 BowSprayPoolCount = 48;
	static constexpr int32 ExhaustPoolCount = 22;

	static FQuat MakeBillboardFacingQuat(const FVector& BillboardPos, const FVector& CameraPos, float RollDeg)
	{
		const FVector ToCam = (CameraPos - BillboardPos).GetSafeNormal();
		if (ToCam.IsNearlyZero())
		{
			return FQuat::Identity;
		}
		// /Engine/BasicShapes/Plane lies in XY with normal along +Z, so align local +Z with ToCam.
		const FQuat AlignZ = FRotationMatrix::MakeFromZ(ToCam).ToQuat();
		const FQuat Spin(ToCam, FMath::DegreesToRadians(RollDeg));
		return (Spin * AlignZ).GetNormalized();
	}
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
	OrbitCamera->FieldOfView = 46.0f;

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

	PortNavLight = SetupShipLight(TEXT("PortNavLight"), FVector(520.0f, -390.0f, 525.0f), FLinearColor(1.0f, 0.12f, 0.06f), 1900.0f);
	StarboardNavLight = SetupShipLight(TEXT("StarboardNavLight"), FVector(520.0f, 390.0f, 525.0f), FLinearColor(0.10f, 1.0f, 0.32f), 1900.0f);
	MastheadLight = SetupShipLight(TEXT("MastheadLight"), FVector(350.0f, 0.0f, 845.0f), FLinearColor(1.0f, 0.96f, 0.85f), 2800.0f);
	AftDeckFlood = SetupShipLight(TEXT("AftDeckFlood"), FVector(-900.0f, 0.0f, 600.0f), FLinearColor(1.0f, 0.84f, 0.60f), 3800.0f);
	BridgeInteriorLight = SetupShipLight(TEXT("BridgeInteriorLight"), FVector(620.0f, 0.0f, 505.0f), FLinearColor(1.0f, 0.72f, 0.38f), 2200.0f);

	auto SetupFxISM = [this](const TCHAR* Name)
	{
		UInstancedStaticMeshComponent* Comp = CreateDefaultSubobject<UInstancedStaticMeshComponent>(Name);
		Comp->SetupAttachment(RootPivot);
		Comp->SetUsingAbsoluteLocation(true);
		Comp->SetUsingAbsoluteRotation(true);
		Comp->SetUsingAbsoluteScale(true);
		Comp->SetCollisionEnabled(ECollisionEnabled::NoCollision);
		Comp->SetGenerateOverlapEvents(false);
		Comp->SetCastShadow(false);
		Comp->SetCanEverAffectNavigation(false);
		Comp->SetVisibility(false);
		return Comp;
	};

	WakeFoamISM = SetupFxISM(TEXT("WakeFoamISM"));
	BowSprayISM = SetupFxISM(TEXT("BowSprayISM"));
	FunnelExhaustISM = SetupFxISM(TEXT("FunnelExhaustISM"));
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

	StabilizedCameraAnchorCm = FVector(GetActorLocation().X, GetActorLocation().Y, GetActorLocation().Z + 235.0f);
	CurrentOrbitYawDeg = TargetOrbitYawDeg;
	CurrentOrbitPitchDeg = TargetOrbitPitchDeg;
	CurrentBridgeYawDeg = TargetBridgeYawDeg;
	CurrentBridgePitchDeg = TargetBridgePitchDeg;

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

	InitializeSeaFX();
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
	IA_CycleCamera = CreateAction(TEXT("IA_CycleShipCamera"), EInputActionValueType::Boolean);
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
	RuntimeMappingContext->MapKey(IA_CycleCamera, EKeys::V);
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
		EnhancedInput->BindAction(IA_CycleCamera, ETriggerEvent::Started, this, &AResearchShip::CycleCameraMode);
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

void AResearchShip::SetCameraMode(EShipCameraMode NewMode)
{
	CameraMode = NewMode;
	const float ShipYaw = ShipQuat.Rotator().Yaw;

	switch (CameraMode)
	{
	case EShipCameraMode::SeaLevelChase:
		TargetOrbitYawDeg = FRotator::NormalizeAxis(ShipYaw - 148.0f);
		TargetOrbitPitchDeg = -6.5f;
		TargetArmLengthCm = 3550.0f;
		break;

	case EShipCameraMode::BridgeWing:
		TargetBridgeYawDeg = -142.0f;
		TargetBridgePitchDeg = -8.0f;
		break;

	case EShipCameraMode::FreeOrbit:
		TargetOrbitPitchDeg = -14.0f;
		TargetArmLengthCm = 4800.0f;
		break;
	}
}

void AResearchShip::CycleCameraMode()
{
	const uint8 NextIndex = (static_cast<uint8>(CameraMode) + 1) % 3;
	SetCameraMode(static_cast<EShipCameraMode>(NextIndex));
}

FString AResearchShip::GetCameraModeName() const
{
	switch (CameraMode)
	{
	case EShipCameraMode::SeaLevelChase: return TEXT("Sea-Level");
	case EShipCameraMode::BridgeWing:    return TEXT("Bridge Deck");
	case EShipCameraMode::FreeOrbit:     return TEXT("Free Orbit");
	default:                             return TEXT("Sea-Level");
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
	if (CameraMode == EShipCameraMode::BridgeWing)
	{
		TargetBridgeYawDeg = FRotator::NormalizeAxis(TargetBridgeYawDeg + LookDelta.X * CameraOrbitSensitivity);
		TargetBridgePitchDeg = FMath::Clamp(TargetBridgePitchDeg + LookDelta.Y * CameraOrbitSensitivity, -45.0f, 28.0f);
		return;
	}

	TargetOrbitYawDeg = FRotator::NormalizeAxis(TargetOrbitYawDeg + LookDelta.X * CameraOrbitSensitivity);
	const float MaxPitch = (CameraMode == EShipCameraMode::SeaLevelChase) ? 6.0f : -3.5f;
	TargetOrbitPitchDeg = FMath::Clamp(TargetOrbitPitchDeg + LookDelta.Y * CameraOrbitSensitivity, -68.0f, MaxPitch);
}

void AResearchShip::OnZoomInput(const FInputActionValue& Value)
{
	if (CameraMode == EShipCameraMode::BridgeWing)
	{
		return;
	}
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
	UpdateCameraSystem(ClampedDt, NewWorldLocCm);
	UpdateSeaFX(ClampedDt);
}

void AResearchShip::UpdateCameraSystem(float DeltaTime, const FVector& ShipWorldLocCm)
{
	if (!CameraBoom || !OrbitCamera)
	{
		return;
	}

	CameraClockSec += DeltaTime;
	const UWorld* World = GetWorld();

	if (CameraMode == EShipCameraMode::BridgeWing)
	{
		OrbitCamera->FieldOfView = FMath::FInterpTo(OrbitCamera->FieldOfView, 68.0f, DeltaTime, 5.5f);

		const float YawDelta = FMath::FindDeltaAngleDegrees(CurrentBridgeYawDeg, TargetBridgeYawDeg);
		CurrentBridgeYawDeg = FRotator::NormalizeAxis(CurrentBridgeYawDeg + YawDelta * FMath::Clamp(DeltaTime * 11.0f, 0.0f, 1.0f));
		CurrentBridgePitchDeg = FMath::FInterpTo(CurrentBridgePitchDeg, TargetBridgePitchDeg, DeltaTime, 11.0f);

		// Human-eye deck perspective standing on the starboard bridge wing (+X bow, +Y starboard, +Z up).
		const FVector BridgeEyeWorld = GetActorTransform().TransformPosition(FVector(240.0f, 395.0f, WaterlineOffsetCm + 325.0f));

		const FRotator ShipRot = ShipQuat.Rotator();
		const FRotator StabilizedDeckRot(
			FMath::Clamp(ShipRot.Pitch * 0.45f + CurrentBridgePitchDeg, -55.0f, 38.0f),
			FRotator::NormalizeAxis(ShipRot.Yaw + CurrentBridgeYawDeg),
			ShipRot.Roll * 0.35f);

		CameraBoom->SetWorldLocation(BridgeEyeWorld);
		CameraBoom->SetWorldRotation(StabilizedDeckRot);
		CameraBoom->TargetArmLength = 0.0f;
		return;
	}

	const bool bSeaLevel = (CameraMode == EShipCameraMode::SeaLevelChase);
	const float DesiredFov = bSeaLevel ? 46.0f : 52.0f;
	OrbitCamera->FieldOfView = FMath::FInterpTo(OrbitCamera->FieldOfView, DesiredFov, DeltaTime, 5.0f);

	StabilizedCameraAnchorCm.X = FMath::FInterpTo(StabilizedCameraAnchorCm.X, ShipWorldLocCm.X, DeltaTime, 5.5f);
	StabilizedCameraAnchorCm.Y = FMath::FInterpTo(StabilizedCameraAnchorCm.Y, ShipWorldLocCm.Y, DeltaTime, 5.5f);

	const float BaseAnchorHeight = bSeaLevel ? 235.0f : 420.0f;
	const float TargetMeanZCm = FMath::Clamp(static_cast<float>(ShipWorldLocCm.Z) * 0.25f, -120.0f, 200.0f) + BaseAnchorHeight;
	StabilizedCameraAnchorCm.Z = FMath::FInterpTo(StabilizedCameraAnchorCm.Z, TargetMeanZCm, DeltaTime, 1.15f);

	const float YawDelta = FMath::FindDeltaAngleDegrees(CurrentOrbitYawDeg, TargetOrbitYawDeg);
	CurrentOrbitYawDeg = FRotator::NormalizeAxis(CurrentOrbitYawDeg + YawDelta * FMath::Clamp(DeltaTime * 9.0f, 0.0f, 1.0f));
	CurrentOrbitPitchDeg = FMath::FInterpTo(CurrentOrbitPitchDeg, TargetOrbitPitchDeg, DeltaTime, 9.0f);

	const float SmoothedArm = FMath::FInterpTo(CameraBoom->TargetArmLength, TargetArmLengthCm, DeltaTime, 7.0f);
	const FRotator CamRot(CurrentOrbitPitchDeg, CurrentOrbitYawDeg, 0.0f);

	// Keep the low sea-level camera skimming safely above passing wave crests so swells never dunk the lens.
	FVector FinalAnchor = StabilizedCameraAnchorCm;
	if (World)
	{
		const FVector ApproxCamWorld = FinalAnchor - CamRot.Vector() * SmoothedArm;
		const FOceanWaveSampler::FSampleResult CamWave = FOceanWaveSampler::SampleSurfaceHeight(World, ApproxCamWorld, OceanParams);
		const float MinCamZ = CamWave.SurfaceZ + (bSeaLevel ? 155.0f : 220.0f);
		if (ApproxCamWorld.Z < MinCamZ)
		{
			FinalAnchor.Z += (MinCamZ - static_cast<float>(ApproxCamWorld.Z));
		}
	}

	CameraBoom->SetWorldLocation(FinalAnchor);
	CameraBoom->SetWorldRotation(CamRot);
	CameraBoom->TargetArmLength = SmoothedArm;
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

	// Heavy 380-ton steel vessel rotational inertia (slow, dignified 6-8 s roll/pitch period).
	const float InertiaRoll = MassKg * (HullBeamM * HullBeamM + HullDepthM * HullDepthM) / 12.0f * 2.85f;
	const float InertiaPitch = MassKg * (HullLengthM * HullLengthM + HullDepthM * HullDepthM) / 12.0f * 2.95f;
	const float InertiaYaw = MassKg * (HullLengthM * HullLengthM + HullBeamM * HullBeamM) / 12.0f * 1.75f;

	const FVector CoGLocalM(0.0f, 0.0f, -1.65f * FMath::Clamp(KeelStability, 0.35f, 2.5f));

	FVector TotalForceWorld(0.0f, 0.0f, -MassKg * GravityMS2);
	FVector TotalTorqueLocal = FVector::ZeroVector;

	const float FullHullBuoyancyN = RefMassKg * GravityMS2 * 1.85f;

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

		const float SubFraction = FMath::Clamp(SubmersionM / FMath::Max(Cell.CellDepthM, 0.5f), 0.0f, 1.18f);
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
		const float DragY = -(210000.0f * LocalPointVel.Y + 46000.0f * LocalPointVel.Y * FMath::Abs(LocalPointVel.Y)) * DragScale;

		// Strong hydrodynamic heave damping (entrained water + flat-bottom steel hull).
		const float SlamBoost = (LocalPointVel.Z < 0.0f) ? 1.55f : 1.0f;
		const float DragZ = -(460000.0f * LocalPointVel.Z + 110000.0f * LocalPointVel.Z * FMath::Abs(LocalPointVel.Z)) * DragScale * SlamBoost;

		CellForceWorld += ShipQuat.RotateVector(FVector(DragX, DragY, DragZ));
		TotalForceWorld += CellForceWorld;

		const FVector CellForceLocal = ShipQuat.UnrotateVector(CellForceWorld);
		TotalTorqueLocal += FVector::CrossProduct(LeverLocal, CellForceLocal);
	}

	bLastSampleFromWaterPlugin = bAnyWaterPlugin;
	SubmergedHullFraction = FMath::Clamp(SubmergedWeightSum, 0.0f, 1.0f);

	if (bBowWasAirborne && bBowSubmergedNow && BowDownwardEntrySpeed > 1.05f)
	{
		const float SlamG = FMath::Clamp((BowDownwardEntrySpeed - 0.95f) * 0.30f, 0.0f, 1.85f);
		if (SlamG > CurrentBowSlamG)
		{
			CurrentBowSlamG = SlamG;
		}
		if (bSeaFXReady && SlamG > 0.10f)
		{
			SpawnBowSprayBurst(FMath::Clamp(FMath::RoundToInt(4.0f + SlamG * 8.0f), 4, 14), FMath::Clamp(0.45f + SlamG * 0.9f, 0.45f, 1.5f));
		}
	}
	bBowWasAirborne = !bBowSubmergedNow;

	const FVector LocalUpOfWorld = ShipQuat.UnrotateVector(FVector::UpVector);
	const float RollTiltSin = FMath::Clamp(-LocalUpOfWorld.Y, -1.0f, 1.0f);
	const float PitchTiltSin = FMath::Clamp(LocalUpOfWorld.X, -1.0f, 1.0f);
	const float RightingScale = MassKg * GravityMS2 * FMath::Clamp(KeelStability, 0.35f, 2.5f);

	// Bilge-keel roll/pitch damping prevents cork-like snapping while preserving heavy ocean swell motion.
	TotalTorqueLocal.X += -RollTiltSin * RightingScale * 1.65f - AngularVelLocalRad.X * InertiaRoll * 2.15f;
	TotalTorqueLocal.Y += -PitchTiltSin * RightingScale * 2.80f - AngularVelLocalRad.Y * InertiaPitch * 2.35f;
	TotalTorqueLocal.Z += -AngularVelLocalRad.Z * InertiaYaw * 1.75f;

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

	FVector LinearAcc = TotalForceWorld / MassKg;
	// Vertical added mass (entrained water beneath a 38m steel hull resists rapid bobbing).
	LinearAcc.Z /= 1.85f;
	LinearVelMS += LinearAcc * SubDt;
	LinearVelMS.X = FMath::Clamp(LinearVelMS.X, -22.0f, 22.0f);
	LinearVelMS.Y = FMath::Clamp(LinearVelMS.Y, -22.0f, 22.0f);
	LinearVelMS.Z = FMath::Clamp(LinearVelMS.Z, -10.0f, 10.0f);
	ShipPosM += LinearVelMS * SubDt;

	AngularVelLocalRad.X = FMath::Clamp(AngularVelLocalRad.X + (TotalTorqueLocal.X / InertiaRoll) * SubDt, -1.1f, 1.1f);
	AngularVelLocalRad.Y = FMath::Clamp(AngularVelLocalRad.Y + (TotalTorqueLocal.Y / InertiaPitch) * SubDt, -0.85f, 0.85f);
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
	RefreshSeaFXMaterials();
}

void AResearchShip::SetMaritimeLightsFactor(float Factor)
{
	const float F = FMath::Clamp(Factor, 0.0f, 1.0f);
	const float NavFactor = FMath::Max(F, 0.24f);
	const float BridgeFactor = FMath::Max(F, 0.38f);

	auto ApplyLight = [](UPointLightComponent* Light, float MaxIntensity, float LightFactor)
	{
		if (Light)
		{
			const bool bShow = LightFactor > 0.04f;
			Light->SetIntensity(MaxIntensity * LightFactor);
			Light->SetVisibility(bShow);
		}
	};

	ApplyLight(PortNavLight, 20000.0f, NavFactor);
	ApplyLight(StarboardNavLight, 20000.0f, NavFactor);
	ApplyLight(MastheadLight, 26000.0f, NavFactor);
	ApplyLight(AftDeckFlood, 65000.0f, F);
	ApplyLight(BridgeInteriorLight, 34000.0f, BridgeFactor);
}

void AResearchShip::InitializeSeaFX()
{
	UStaticMesh* PlaneMesh = LoadObject<UStaticMesh>(nullptr, TEXT("/Engine/BasicShapes/Plane.Plane"));
	if (!PlaneMesh)
	{
		return;
	}

	UMaterialInterface* FoamMat = LoadObject<UMaterialInterface>(
		nullptr,
		TEXT("/Game/Assets/Ship/M_ShipWakeFoam.M_ShipWakeFoam"),
		nullptr,
		LOAD_NoWarn);
	UMaterialInterface* SprayMat = LoadObject<UMaterialInterface>(
		nullptr,
		TEXT("/Game/Assets/Ship/M_ShipSprayPlume.M_ShipSprayPlume"),
		nullptr,
		LOAD_NoWarn);

	if (!FoamMat && !SprayMat)
	{
		// Materials have not been generated yet (run Tools/UE5/setup_ship_overhaul.py).
		return;
	}

	if (WakeFoamISM && FoamMat)
	{
		WakeFoamMID = UMaterialInstanceDynamic::Create(FoamMat, this);
		WakeFoamISM->SetStaticMesh(PlaneMesh);
		WakeFoamISM->SetMaterial(0, WakeFoamMID);
		WakeFoamISM->SetNumCustomDataFloats(1);
		WakeFoamISM->ClearInstances();

		WakeTrailPool.SetNum(WakeTrailPatchCount);
		WakeTransforms.SetNum(TotalWakePatchCount);
		for (int32 I = 0; I < TotalWakePatchCount; ++I)
		{
			WakeTransforms[I] = FTransform(FQuat::Identity, FVector::ZeroVector, FVector::ZeroVector);
			WakeFoamISM->AddInstance(WakeTransforms[I], true);
			WakeFoamISM->SetCustomDataValue(I, 0, 0.0f, false);
		}
		WakeFoamISM->SetVisibility(true);
	}

	if (BowSprayISM && SprayMat)
	{
		BowSprayMID = UMaterialInstanceDynamic::Create(SprayMat, this);
		BowSprayISM->SetStaticMesh(PlaneMesh);
		BowSprayISM->SetMaterial(0, BowSprayMID);
		BowSprayISM->SetNumCustomDataFloats(1);
		BowSprayISM->ClearInstances();

		BowSprayPool.SetNum(BowSprayPoolCount);
		SprayTransforms.SetNum(BowSprayPoolCount);
		for (int32 I = 0; I < BowSprayPoolCount; ++I)
		{
			SprayTransforms[I] = FTransform(FQuat::Identity, FVector::ZeroVector, FVector::ZeroVector);
			BowSprayISM->AddInstance(SprayTransforms[I], true);
			BowSprayISM->SetCustomDataValue(I, 0, 0.0f, false);
		}
		BowSprayISM->SetVisibility(true);
	}

	if (FunnelExhaustISM && SprayMat)
	{
		ExhaustMID = UMaterialInstanceDynamic::Create(SprayMat, this);
		FunnelExhaustISM->SetStaticMesh(PlaneMesh);
		FunnelExhaustISM->SetMaterial(0, ExhaustMID);
		FunnelExhaustISM->SetNumCustomDataFloats(1);
		FunnelExhaustISM->ClearInstances();

		ExhaustPool.SetNum(ExhaustPoolCount);
		ExhaustTransforms.SetNum(ExhaustPoolCount);
		for (int32 I = 0; I < ExhaustPoolCount; ++I)
		{
			ExhaustTransforms[I] = FTransform(FQuat::Identity, FVector::ZeroVector, FVector::ZeroVector);
			FunnelExhaustISM->AddInstance(ExhaustTransforms[I], true);
			FunnelExhaustISM->SetCustomDataValue(I, 0, 0.0f, false);
		}
		FunnelExhaustISM->SetVisibility(true);
	}

	bSeaFXReady = (WakeFoamMID != nullptr) || (BowSprayMID != nullptr) || (ExhaustMID != nullptr);
	RefreshSeaFXMaterials();
}

void AResearchShip::RefreshSeaFXMaterials()
{
	const float Daylight = FMath::Clamp(CurrentSunIntensity / 10.0f, 0.08f, 1.25f);
	const FLinearColor FoamTint(
		FMath::Lerp(0.14f, 0.96f, FMath::Clamp(Daylight, 0.0f, 1.0f)) * FMath::Lerp(0.75f, CurrentSunColor.R, 0.55f),
		FMath::Lerp(0.20f, 0.98f, FMath::Clamp(Daylight, 0.0f, 1.0f)) * FMath::Lerp(0.82f, CurrentSunColor.G, 0.50f),
		FMath::Lerp(0.28f, 1.00f, FMath::Clamp(Daylight, 0.0f, 1.0f)) * FMath::Lerp(0.88f, CurrentSunColor.B, 0.45f),
		1.0f);

	const FLinearColor SprayTint(
		FoamTint.R * 0.96f,
		FoamTint.G * 0.98f,
		FMath::Min(1.0f, FoamTint.B * 1.02f),
		1.0f);

	const FLinearColor ExhaustTint(
		FMath::Lerp(0.06f, 0.24f, FMath::Clamp(Daylight, 0.0f, 1.0f)),
		FMath::Lerp(0.07f, 0.25f, FMath::Clamp(Daylight, 0.0f, 1.0f)),
		FMath::Lerp(0.09f, 0.28f, FMath::Clamp(Daylight, 0.0f, 1.0f)),
		1.0f);

	if (WakeFoamMID)
	{
		WakeFoamMID->SetVectorParameterValue(TEXT("TintColor"), FoamTint);
	}
	if (BowSprayMID)
	{
		BowSprayMID->SetVectorParameterValue(TEXT("TintColor"), SprayTint);
	}
	if (ExhaustMID)
	{
		ExhaustMID->SetVectorParameterValue(TEXT("TintColor"), ExhaustTint);
	}
}

void AResearchShip::SpawnBowSprayBurst(int32 Count, float Intensity)
{
	if (!BowSprayMID || BowSprayPool.IsEmpty())
	{
		return;
	}

	const FRotator FlatYaw(0.0f, ShipQuat.Rotator().Yaw, 0.0f);
	const FVector ForwardXY = FlatYaw.Vector();
	const FVector RightXY = FRotationMatrix(FlatYaw).GetScaledAxis(EAxis::Y);
	const FVector ShipLocCm = ShipPosM * 100.0f;

	const float WindRad = FMath::DegreesToRadians(OceanParams.WindDirectionDeg);
	const FVector WindXY(FMath::Cos(WindRad), FMath::Sin(WindRad), 0.0f);

	for (int32 I = 0; I < Count; ++I)
	{
		FSprayPuff& Puff = BowSprayPool[SprayRingCursor];
		SprayRingCursor = (SprayRingCursor + 1) % BowSprayPool.Num();

		const float SideSign = ((I & 1) == 0) ? 1.0f : -1.0f;
		const float AlongBowCm = FMath::FRandRange(1250.0f, 1740.0f);
		const float BeamAtBowCm = FMath::Lerp(320.0f, 145.0f, (AlongBowCm - 1250.0f) / 490.0f);

		Puff.WorldPos = ShipLocCm
			+ ForwardXY * AlongBowCm
			+ RightXY * (SideSign * (BeamAtBowCm + FMath::FRandRange(-20.0f, 65.0f)))
			+ FVector(0.0f, 0.0f, FMath::FRandRange(20.0f, 120.0f));

		const float OutSpeed = FMath::FRandRange(190.0f, 440.0f) * Intensity;
		const float UpSpeed = FMath::FRandRange(260.0f, 560.0f) * Intensity;
		const float FwdCarry = FMath::Max(0.0f, ForwardSpeedMS) * 65.0f;

		Puff.VelCmS = ForwardXY * FwdCarry
			+ RightXY * (SideSign * OutSpeed)
			+ WindXY * FMath::FRandRange(80.0f, 210.0f)
			+ FVector(0.0f, 0.0f, UpSpeed);

		Puff.BaseScale = FMath::FRandRange(1.4f, 2.6f) * FMath::Clamp(Intensity, 0.6f, 1.4f);
		Puff.GrowPerSec = FMath::FRandRange(1.5f, 2.7f);
		Puff.Age = 0.0f;
		Puff.MaxAge = FMath::FRandRange(1.25f, 2.15f);
		Puff.PeakOpacity = FMath::Clamp(FMath::FRandRange(0.42f, 0.72f) * Intensity, 0.25f, 0.82f);
		Puff.RollDeg = FMath::FRandRange(0.0f, 360.0f);
		Puff.RollRateDeg = SideSign * FMath::FRandRange(18.0f, 52.0f);
	}
}

void AResearchShip::UpdateSeaFX(float DeltaTime)
{
	if (!bSeaFXReady || DeltaTime <= SMALL_NUMBER)
	{
		return;
	}

	const UWorld* World = GetWorld();
	if (!World)
	{
		return;
	}

	FxClockSec += DeltaTime;

	const FVector ShipLocCm = ShipPosM * 100.0f;
	const FRotator FlatYaw(0.0f, ShipQuat.Rotator().Yaw, 0.0f);
	const FVector ForwardXY = FlatYaw.Vector();
	const FVector RightXY = FRotationMatrix(FlatYaw).GetScaledAxis(EAxis::Y);

	const float SpeedAbs = FMath::Abs(ForwardSpeedMS);
	const float Speed01 = FMath::Clamp(SpeedAbs / 8.0f, 0.0f, 1.0f);
	const float ThrottleAbs = FMath::Abs(Throttle);
	const float SeaHeightM = FOceanWaveSampler::GetEstimatedSignificantWaveHeightMeters(OceanParams);
	const float SeaRough01 = FMath::Clamp((SeaHeightM - 0.3f) / 3.5f, 0.0f, 1.0f);

	const float WindRad = FMath::DegreesToRadians(OceanParams.WindDirectionDeg);
	const FVector WindXY(FMath::Cos(WindRad), FMath::Sin(WindRad), 0.0f);

	// Resolve active viewer camera for spray & exhaust billboards (works both on ship & from surfaced sub!).
	FVector ViewerCamPos = OrbitCamera ? OrbitCamera->GetComponentLocation() : (ShipLocCm + FVector(0.0f, 0.0f, 600.0f));
	if (const APlayerController* PC = World->GetFirstPlayerController())
	{
		if (PC->PlayerCameraManager)
		{
			ViewerCamPos = PC->PlayerCameraManager->GetCameraLocation();
		}
	}

	// --- 1. HULL WATERLINE FOAM COLLAR + KELVIN V-WAKE & PROPWASH ---
	if (WakeFoamISM && WakeFoamMID && WakeTransforms.Num() == TotalWakePatchCount)
	{
		// Sample 6 live wave heights around R/V Savvy's hull to drape all 24 waterline collar patches cleanly.
		const float ZBow = FOceanWaveSampler::SampleSurfaceHeight(World, ShipLocCm + ForwardXY * 1700.0f, OceanParams).SurfaceZ;
		const float ZMidPort = FOceanWaveSampler::SampleSurfaceHeight(World, ShipLocCm - RightXY * 430.0f, OceanParams).SurfaceZ;
		const float ZMidStbd = FOceanWaveSampler::SampleSurfaceHeight(World, ShipLocCm + RightXY * 430.0f, OceanParams).SurfaceZ;
		const float ZSternPort = FOceanWaveSampler::SampleSurfaceHeight(World, ShipLocCm - ForwardXY * 1650.0f - RightXY * 380.0f, OceanParams).SurfaceZ;
		const float ZSternStbd = FOceanWaveSampler::SampleSurfaceHeight(World, ShipLocCm - ForwardXY * 1650.0f + RightXY * 380.0f, OceanParams).SurfaceZ;
		const float ZSternCenter = 0.5f * (ZSternPort + ZSternStbd);
		const float ZMidCenter = 0.5f * (ZMidPort + ZMidStbd);

		const float WavePitchDeg = FMath::Clamp(FMath::RadiansToDegrees(FMath::Atan2(ZBow - ZSternCenter, 3350.0f)), -14.0f, 14.0f);
		const float WaveRollDeg = FMath::Clamp(FMath::RadiansToDegrees(FMath::Atan2(ZMidPort - ZMidStbd, 860.0f)), -14.0f, 14.0f);

		auto SampleHullWaterZ = [&](float LocalXCm, float LocalYCm) -> float
		{
			const float T = FMath::Clamp((LocalXCm + 1700.0f) / 3400.0f, 0.0f, 1.0f);
			const float Side01 = FMath::Clamp((LocalYCm + 420.0f) / 840.0f, 0.0f, 1.0f);
			const float SternZ = FMath::Lerp(ZSternPort, ZSternStbd, Side01);
			const float MidZ = FMath::Lerp(ZMidPort, ZMidStbd, Side01);
			if (T >= 0.5f)
			{
				return FMath::Lerp(MidZ, ZBow, (T - 0.5f) * 2.0f);
			}
			return FMath::Lerp(SternZ, MidZ, T * 2.0f);
		};

		// 24 hull-hugging foam collar patches along bow, port/starboard waterline strakes, and stern transom.
		for (int32 I = 0; I < HullCollarPatchCount; ++I)
		{
			float LocalX = 0.0f;
			float LocalY = 0.0f;
			float PatchScaleX = 3.2f;
			float PatchScaleY = 2.6f;
			float YawOffset = 0.0f;
			float CollarAlpha = 0.42f + 0.34f * Speed01 + 0.18f * SeaRough01;

			if (I < 2)
			{
				// Bow stem cutwater foam (port & starboard bow wave)
				const float Side = (I == 0) ? -1.0f : 1.0f;
				LocalX = 1790.0f;
				LocalY = Side * 155.0f;
				PatchScaleX = 3.6f + 2.4f * Speed01;
				PatchScaleY = 2.8f + 1.8f * Speed01;
				YawOffset = Side * 22.0f;
				CollarAlpha = FMath::Clamp(0.48f + 0.44f * Speed01 + 0.22f * SeaRough01, 0.0f, 0.94f);
			}
			else if (I < 22)
			{
				// 10 port + 10 starboard strake patches hugging R/V Savvy's 36.3 m hull contour
				const int32 SideIdx = I - 2;
				const float Side = (SideIdx < 10) ? -1.0f : 1.0f;
				const float Frac = static_cast<float>(SideIdx % 10) / 9.0f; // 0 = bow shoulder, 1 = stern quarter
				LocalX = FMath::Lerp(1520.0f, -1580.0f, Frac);
				// Beam taper matching measured GLB width (±2.3m bow -> ±4.15m mid -> ±3.7m stern)
				const float HalfBeamCm = (Frac < 0.30f)
					? FMath::Lerp(225.0f, 415.0f, Frac / 0.30f)
					: FMath::Lerp(415.0f, 365.0f, (Frac - 0.30f) / 0.70f);
				const float LapWave = FMath::Sin(FxClockSec * 2.1f + static_cast<float>(I) * 1.17f) * 32.0f;
				LocalY = Side * (HalfBeamCm + 55.0f + LapWave);
				PatchScaleX = 4.4f + 1.1f * Speed01;
				PatchScaleY = 2.2f + 1.2f * Speed01 + 0.7f * SeaRough01;
				YawOffset = Side * ((Frac < 0.25f) ? 14.0f : 4.0f);
				const float Pulse = 0.84f + 0.16f * FMath::Sin(FxClockSec * 1.7f + static_cast<float>(I) * 0.91f);
				CollarAlpha = FMath::Clamp((0.36f + 0.36f * Speed01 + 0.20f * SeaRough01) * Pulse, 0.18f, 0.86f);
			}
			else
			{
				// 2 stern transom wash patches
				const float Side = (I == 22) ? -1.0f : 1.0f;
				LocalX = -1820.0f;
				LocalY = Side * 195.0f;
				PatchScaleX = 3.8f + 2.0f * FMath::Max(Speed01, ThrottleAbs);
				PatchScaleY = 3.4f + 1.8f * FMath::Max(Speed01, ThrottleAbs);
				CollarAlpha = FMath::Clamp(0.40f + 0.45f * FMath::Max(Speed01, ThrottleAbs), 0.25f, 0.92f);
			}

			const float WaterZ = SampleHullWaterZ(LocalX, LocalY);
			const FVector PatchWorld = FVector(
				ShipLocCm.X + ForwardXY.X * LocalX + RightXY.X * LocalY,
				ShipLocCm.Y + ForwardXY.Y * LocalX + RightXY.Y * LocalY,
				WaterZ + 14.0f);
			const FRotator PatchRot(WavePitchDeg, FRotator::NormalizeAxis(FlatYaw.Yaw + YawOffset), WaveRollDeg);
			WakeTransforms[I] = FTransform(PatchRot.Quaternion(), PatchWorld, FVector(PatchScaleX, PatchScaleY, 1.0f));
			WakeFoamISM->SetCustomDataValue(I, 0, CollarAlpha, false);
		}

		// Spawn trailing Kelvin V-wake & stern propwash patches when underway or under power.
		const float WakeActivity = FMath::Max(Speed01, ThrottleAbs * 0.85f);
		if (WakeActivity > 0.04f)
		{
			const float SpawnInterval = FMath::Lerp(0.24f, 0.085f, FMath::Clamp(Speed01, 0.0f, 1.0f));
			WakeSpawnAccum += DeltaTime;
			while (WakeSpawnAccum >= SpawnInterval)
			{
				WakeSpawnAccum -= SpawnInterval;

				auto EmitWake = [&](const FVector& Pos, const FVector2D& DriftXY, float YawDeg, float BaseS, float MaxS, float LifeSec, float PeakA)
				{
					FWakeTrailPatch& Patch = WakeTrailPool[WakeRingCursor];
					WakeRingCursor = (WakeRingCursor + 1) % WakeTrailPool.Num();
					Patch.WorldPos = Pos;
					Patch.DriftVelCmS = DriftXY;
					Patch.YawDeg = YawDeg;
					Patch.BaseScale = BaseS;
					Patch.MaxScale = MaxS;
					Patch.Age = 0.0f;
					Patch.MaxAge = LifeSec;
					Patch.PeakOpacity = PeakA;
					Patch.LastWaveZ = Pos.Z;
				};

				// 1) Stern churning propwash center trail
				const FVector SternPos(
					ShipLocCm.X - ForwardXY.X * 1840.0f + RightXY.X * FMath::FRandRange(-130.0f, 130.0f),
					ShipLocCm.Y - ForwardXY.Y * 1840.0f + RightXY.Y * FMath::FRandRange(-130.0f, 130.0f),
					ZSternCenter);
				const FVector2D PropDrift(-ForwardXY.X * (110.0f * ThrottleAbs), -ForwardXY.Y * (110.0f * ThrottleAbs));
				EmitWake(
					SternPos,
					PropDrift,
					FlatYaw.Yaw + FMath::FRandRange(-18.0f, 18.0f),
					4.2f + 1.8f * WakeActivity,
					10.5f + 5.0f * WakeActivity,
					FMath::FRandRange(6.2f, 8.2f),
					FMath::Clamp(0.42f + 0.44f * WakeActivity, 0.0f, 0.88f));

				// 2) Twin Kelvin V-wake arms diverging at ~19.5 deg from port & starboard bow shoulders
				if (SpeedAbs > 0.75f)
				{
					const float KelvinOutCmS = FMath::Clamp(SpeedAbs * 100.0f * 0.355f, 35.0f, 340.0f);
					for (int32 S = 0; S < 2; ++S)
					{
						const float Side = (S == 0) ? -1.0f : 1.0f;
						const FVector ShoulderPos(
							ShipLocCm.X + ForwardXY.X * 920.0f + RightXY.X * (Side * 440.0f),
							ShipLocCm.Y + ForwardXY.Y * 920.0f + RightXY.Y * (Side * 440.0f),
							FMath::Lerp(ZMidCenter, ZBow, 0.55f));
						const FVector2D OutDrift(RightXY.X * (Side * KelvinOutCmS), RightXY.Y * (Side * KelvinOutCmS));
						EmitWake(
							ShoulderPos,
							OutDrift,
							FRotator::NormalizeAxis(FlatYaw.Yaw + Side * 19.5f + FMath::FRandRange(-8.0f, 8.0f)),
							3.0f + 1.4f * Speed01,
							9.0f + 4.8f * Speed01,
							FMath::FRandRange(7.0f, 9.2f),
							FMath::Clamp(0.28f + 0.48f * Speed01, 0.0f, 0.78f));
					}
				}
			}
		}

		// Integrate all trailing wake patches and write ISM transforms + opacity custom data.
		const int32 FrameBucket = static_cast<int32>(FxClockSec * 60.0f) & 3;
		for (int32 I = 0; I < WakeTrailPatchCount; ++I)
		{
			const int32 Slot = HullCollarPatchCount + I;
			FWakeTrailPatch& Patch = WakeTrailPool[I];
			if (Patch.Age >= Patch.MaxAge)
			{
				WakeTransforms[Slot] = FTransform(FQuat::Identity, FVector::ZeroVector, FVector::ZeroVector);
				WakeFoamISM->SetCustomDataValue(Slot, 0, 0.0f, false);
				continue;
			}

			Patch.Age += DeltaTime;
			const float U = FMath::Clamp(Patch.Age / FMath::Max(Patch.MaxAge, 0.1f), 0.0f, 1.0f);
			const float DriftDamp = FMath::Lerp(1.0f, 0.25f, U);
			Patch.WorldPos.X += static_cast<double>(Patch.DriftVelCmS.X * DriftDamp * DeltaTime);
			Patch.WorldPos.Y += static_cast<double>(Patch.DriftVelCmS.Y * DriftDamp * DeltaTime);

			if ((I & 3) == FrameBucket || Patch.Age < 0.25f)
			{
				Patch.LastWaveZ = FOceanWaveSampler::SampleSurfaceHeight(World, Patch.WorldPos, OceanParams).SurfaceZ;
			}

			const float CurScale = FMath::Lerp(Patch.BaseScale, Patch.MaxScale, FMath::Sqrt(U));
			const float FadeIn = FMath::SmoothStep(0.0f, 0.09f, U);
			const float FadeOut = FMath::Pow(1.0f - U, 1.55f);
			const float Alpha = Patch.PeakOpacity * FadeIn * FadeOut;

			const FVector FinalPos(Patch.WorldPos.X, Patch.WorldPos.Y, static_cast<double>(Patch.LastWaveZ) + 12.0);
			WakeTransforms[Slot] = FTransform(FRotator(0.0f, Patch.YawDeg, 0.0f).Quaternion(), FinalPos, FVector(CurScale, CurScale * 0.78f, 1.0f));
			WakeFoamISM->SetCustomDataValue(Slot, 0, Alpha, false);
		}

		WakeFoamISM->BatchUpdateInstancesTransforms(0, WakeTransforms, true, true, true);
	}

	// --- 2. BOW CUTWATER & SLAM SEA SPRAY ---
	if (BowSprayISM && BowSprayMID && SprayTransforms.Num() == BowSprayPoolCount)
	{
		// Continuous bow spray when driving briskly through waves or punching into chop.
		const float CutwaterDrive = FMath::Clamp((SpeedAbs - 2.2f) / 6.0f, 0.0f, 1.0f) * (0.45f + 0.55f * SeaRough01);
		if (CutwaterDrive > 0.05f)
		{
			SpraySpawnAccum += DeltaTime * (2.5f + 8.0f * CutwaterDrive);
			if (SpraySpawnAccum >= 1.0f)
			{
				const int32 BurstN = FMath::Clamp(FMath::FloorToInt(SpraySpawnAccum), 1, 3);
				SpraySpawnAccum -= static_cast<float>(BurstN);
				SpawnBowSprayBurst(BurstN, 0.45f + 0.55f * CutwaterDrive);
			}
		}

		for (int32 I = 0; I < BowSprayPoolCount; ++I)
		{
			FSprayPuff& Puff = BowSprayPool[I];
			if (Puff.Age >= Puff.MaxAge)
			{
				SprayTransforms[I] = FTransform(FQuat::Identity, FVector::ZeroVector, FVector::ZeroVector);
				BowSprayISM->SetCustomDataValue(I, 0, 0.0f, false);
				continue;
			}

			Puff.Age += DeltaTime;
			const float U = FMath::Clamp(Puff.Age / FMath::Max(Puff.MaxAge, 0.1f), 0.0f, 1.0f);
			Puff.VelCmS.Z -= 490.0f * DeltaTime;
			Puff.VelCmS.X = FMath::FInterpTo(static_cast<float>(Puff.VelCmS.X), static_cast<float>(WindXY.X) * 180.0f, DeltaTime, 1.4f);
			Puff.VelCmS.Y = FMath::FInterpTo(static_cast<float>(Puff.VelCmS.Y), static_cast<float>(WindXY.Y) * 180.0f, DeltaTime, 1.4f);
			Puff.WorldPos += Puff.VelCmS * DeltaTime;
			Puff.RollDeg += Puff.RollRateDeg * DeltaTime;

			const float CurScale = Puff.BaseScale + Puff.GrowPerSec * Puff.Age;
			const float Alpha = Puff.PeakOpacity * FMath::SmoothStep(0.0f, 0.14f, U) * FMath::Pow(1.0f - U, 1.35f);
			const FQuat BillQuat = MakeBillboardFacingQuat(Puff.WorldPos, ViewerCamPos, Puff.RollDeg);

			SprayTransforms[I] = FTransform(BillQuat, Puff.WorldPos, FVector(CurScale));
			BowSprayISM->SetCustomDataValue(I, 0, Alpha, false);
		}
		BowSprayISM->BatchUpdateInstancesTransforms(0, SprayTransforms, true, true, true);
	}

	// --- 3. FUNNEL DIESEL EXHAUST PLUME ---
	if (FunnelExhaustISM && ExhaustMID && ExhaustTransforms.Num() == ExhaustPoolCount)
	{
		ExhaustSpawnAccum += DeltaTime;
		const float ExhaustInterval = FMath::Lerp(0.24f, 0.13f, ThrottleAbs);
		if (ExhaustSpawnAccum >= ExhaustInterval)
		{
			ExhaustSpawnAccum = 0.0f;
			FSprayPuff& Wisp = ExhaustPool[ExhaustRingCursor];
			ExhaustRingCursor = (ExhaustRingCursor + 1) % ExhaustPool.Num();

			// Funnel exhaust outlet in RootPivot/Actor space (+X bow, -X stern, +Z up)
			Wisp.WorldPos = GetActorTransform().TransformPosition(FVector(-250.0f, FMath::FRandRange(-25.0f, 25.0f), WaterlineOffsetCm + 345.0f));
			const float BreezeCmS = 175.0f + 220.0f * SeaRough01;
			Wisp.VelCmS = WindXY * BreezeCmS
				- ForwardXY * (ForwardSpeedMS * 45.0f)
				+ FVector(FMath::FRandRange(-25.0f, 25.0f), FMath::FRandRange(-25.0f, 25.0f), FMath::FRandRange(135.0f, 205.0f) + ThrottleAbs * 75.0f);
			Wisp.BaseScale = 0.85f + 0.35f * ThrottleAbs;
			Wisp.GrowPerSec = 0.92f + 0.35f * ThrottleAbs;
			Wisp.Age = 0.0f;
			Wisp.MaxAge = FMath::FRandRange(3.2f, 4.4f);
			Wisp.PeakOpacity = 0.13f + 0.21f * ThrottleAbs;
			Wisp.RollDeg = FMath::FRandRange(0.0f, 360.0f);
			Wisp.RollRateDeg = FMath::FRandRange(-24.0f, 24.0f);
		}

		for (int32 I = 0; I < ExhaustPoolCount; ++I)
		{
			FSprayPuff& Wisp = ExhaustPool[I];
			if (Wisp.Age >= Wisp.MaxAge)
			{
				ExhaustTransforms[I] = FTransform(FQuat::Identity, FVector::ZeroVector, FVector::ZeroVector);
				FunnelExhaustISM->SetCustomDataValue(I, 0, 0.0f, false);
				continue;
			}

			Wisp.Age += DeltaTime;
			const float U = FMath::Clamp(Wisp.Age / FMath::Max(Wisp.MaxAge, 0.1f), 0.0f, 1.0f);
			Wisp.VelCmS.Z = FMath::FInterpTo(static_cast<float>(Wisp.VelCmS.Z), 65.0f, DeltaTime, 0.75f);
			Wisp.WorldPos += Wisp.VelCmS * DeltaTime;
			Wisp.RollDeg += Wisp.RollRateDeg * DeltaTime;

			const float CurScale = Wisp.BaseScale + Wisp.GrowPerSec * Wisp.Age;
			const float Alpha = Wisp.PeakOpacity * FMath::SmoothStep(0.0f, 0.16f, U) * FMath::Pow(1.0f - U, 1.45f);
			const FQuat BillQuat = MakeBillboardFacingQuat(Wisp.WorldPos, ViewerCamPos, Wisp.RollDeg);

			ExhaustTransforms[I] = FTransform(BillQuat, Wisp.WorldPos, FVector(CurScale));
			FunnelExhaustISM->SetCustomDataValue(I, 0, Alpha, false);
		}
		FunnelExhaustISM->BatchUpdateInstancesTransforms(0, ExhaustTransforms, true, true, true);
	}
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
