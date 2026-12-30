#include "Submarine/SubmarinePawn.h"

#include "Ocean/OceanWaveSampler.h"
#include "Ship/ResearchShip.h"

#include "AssetRegistry/AssetRegistryModule.h"
#include "Camera/CameraComponent.h"
#include "Components/AudioComponent.h"
#include "Components/ExponentialHeightFogComponent.h"
#include "Components/PointLightComponent.h"
#include "Components/SceneComponent.h"
#include "Components/SpotLightComponent.h"
#include "Components/StaticMeshComponent.h"
#include "Engine/ExponentialHeightFog.h"
#include "Engine/LocalPlayer.h"
#include "Engine/StaticMesh.h"
#include "Engine/StaticMeshActor.h"
#include "CollisionQueryParams.h"
#include "Engine/HitResult.h"
#include "Engine/Scene.h"
#include "HAL/IConsoleManager.h"
#include "EngineUtils.h"
#include "EnhancedInputComponent.h"
#include "EnhancedInputSubsystems.h"
#include "GameFramework/PlayerController.h"
#include "InputAction.h"
#include "InputCoreTypes.h"
#include "InputMappingContext.h"
#include "InputModifiers.h"
#include "Modules/ModuleManager.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "Sound/SoundBase.h"

namespace
{
	// First-person camera positions inside Cockpit 07 v2 (UE cm: +X forward toward bow dome, +Z up)
	const FVector FullCockpitEyeCm(-42.0f, 0.0f, 3.5f);
	const FVector PanoramicEyeCm(26.0f, 0.0f, 6.0f);
	constexpr float FullCockpitFov = 66.0f;
	constexpr float PanoramicFov = 66.0f;

	// Center console yoke socket position in Actor +X forward space
	const FVector HelmBasePosCm(84.0f, 0.0f, -39.0f);
}

ASubmarinePawn::ASubmarinePawn()
{
	PrimaryActorTick.bCanEverTick = true;

	SubRoot = CreateDefaultSubobject<USceneComponent>(TEXT("SubRoot"));
	SetRootComponent(SubRoot);

	CockpitPivot = CreateDefaultSubobject<USceneComponent>(TEXT("CockpitPivot"));
	CockpitPivot->SetupAttachment(SubRoot);
	CockpitPivot->SetRelativeRotation(FRotator(0.0f, CockpitYawOffsetDeg, 0.0f));

	auto CreateCockpitMesh = [this](const TCHAR* Name)
	{
		UStaticMeshComponent* Mesh = CreateDefaultSubobject<UStaticMeshComponent>(Name);
		Mesh->SetupAttachment(CockpitPivot);
		Mesh->SetCollisionEnabled(ECollisionEnabled::NoCollision);
		Mesh->SetCastShadow(false);
		return Mesh;
	};

	PressureCabinMesh = CreateCockpitMesh(TEXT("PressureCabinMesh"));
	HardwareMesh = CreateCockpitMesh(TEXT("HardwareMesh"));
	EdgeWearMesh = CreateCockpitMesh(TEXT("EdgeWearMesh"));

	HelmPivot = CreateDefaultSubobject<USceneComponent>(TEXT("HelmPivot"));
	HelmPivot->SetupAttachment(SubRoot);
	HelmPivot->SetRelativeLocation(HelmBasePosCm);

	HelmMesh = CreateDefaultSubobject<UStaticMeshComponent>(TEXT("HelmMesh"));
	HelmMesh->SetupAttachment(HelmPivot);
	HelmMesh->SetRelativeRotation(FRotator(-24.0f, CockpitYawOffsetDeg, 0.0f));
	HelmMesh->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	HelmMesh->SetCastShadow(false);

	// Strictly first-person pilot camera inside Cockpit 07 v2 (defaults to Full Cockpit seat)
	PilotCamera = CreateDefaultSubobject<UCameraComponent>(TEXT("PilotCamera"));
	PilotCamera->SetupAttachment(SubRoot);
	PilotCamera->SetRelativeLocation(FullCockpitEyeCm);
	PilotCamera->FieldOfView = FullCockpitFov;
	// Prevent eye adaptation and bloom from blowing out the view on immersion.
	// The project uses extended luminance range, so these values are EV100.
	PilotCamera->PostProcessBlendWeight = 1.0f;
	PilotCamera->PostProcessSettings.bOverride_AutoExposureMinBrightness = true;
	PilotCamera->PostProcessSettings.bOverride_AutoExposureMaxBrightness = true;
	PilotCamera->PostProcessSettings.AutoExposureMinBrightness = 1.5f;
	PilotCamera->PostProcessSettings.AutoExposureMaxBrightness = 1.5f;
	PilotCamera->PostProcessSettings.bOverride_AutoExposureBias = true;
	PilotCamera->PostProcessSettings.AutoExposureBias = 0.0f;
	PilotCamera->PostProcessSettings.bOverride_BloomIntensity = true;
	PilotCamera->PostProcessSettings.BloomIntensity = 0.10f;

	// Warm tactical cockpit interior lighting
	CabinOverheadLight = CreateDefaultSubobject<UPointLightComponent>(TEXT("CabinOverheadLight"));
	CabinOverheadLight->SetupAttachment(SubRoot);
	CabinOverheadLight->SetRelativeLocation(FVector(-12.0f, 0.0f, 64.0f));
	CabinOverheadLight->SetLightColor(FLinearColor(1.0f, 0.78f, 0.50f));
	CabinOverheadLight->SetIntensity(950.0f);
	CabinOverheadLight->SetAttenuationRadius(260.0f);
	CabinOverheadLight->SetCastShadows(false);

	ConsoleGlowLight = CreateDefaultSubobject<UPointLightComponent>(TEXT("ConsoleGlowLight"));
	ConsoleGlowLight->SetupAttachment(SubRoot);
	ConsoleGlowLight->SetRelativeLocation(FVector(55.0f, 0.0f, -18.0f));
	ConsoleGlowLight->SetLightColor(FLinearColor(0.24f, 0.88f, 0.76f));
	ConsoleGlowLight->SetIntensity(420.0f);
	ConsoleGlowLight->SetAttenuationRadius(190.0f);
	ConsoleGlowLight->SetCastShadows(false);

	// Twin exterior volumetric floodlights mounted on lower bow frame
	auto CreateFloodlight = [this](const TCHAR* Name, float SideYCm)
	{
		USpotLightComponent* Spot = CreateDefaultSubobject<USpotLightComponent>(Name);
		Spot->SetupAttachment(SubRoot);
		Spot->SetRelativeLocation(FVector(138.0f, SideYCm, -26.0f));
		Spot->SetRelativeRotation(FRotator(-6.0f, SideYCm > 0.0f ? -3.0f : 3.0f, 0.0f));
		Spot->SetLightColor(FLinearColor(0.86f, 0.95f, 1.0f));
		Spot->SetIntensity(220000.0f);
		Spot->SetAttenuationRadius(9500.0f);
		Spot->SetInnerConeAngle(16.0f);
		Spot->SetOuterConeAngle(36.0f);
		Spot->SetVolumetricScatteringIntensity(0.15f);
		Spot->SetCastShadows(false);
		return Spot;
	};

	PortFloodlight = CreateFloodlight(TEXT("PortFloodlight"), -78.0f);
	StarboardFloodlight = CreateFloodlight(TEXT("StarboardFloodlight"), 78.0f);

	// Water materials can substantially attenuate the real directional sun. A
	// broad, non-shadowed fill beneath the surface approximates transmitted
	// daylight locally, rather than making the entire ocean emissive.
	ShallowSunFill = CreateDefaultSubobject<USpotLightComponent>(TEXT("ShallowSunFill"));
	ShallowSunFill->SetupAttachment(SubRoot);
	ShallowSunFill->SetAbsolute(true, true, false);
	ShallowSunFill->SetMobility(EComponentMobility::Movable);
	ShallowSunFill->SetIntensityUnits(ELightUnits::Candelas);
	ShallowSunFill->SetIntensity(0.0f);
	ShallowSunFill->SetLightColor(FLinearColor(0.86f, 0.96f, 1.0f));
	ShallowSunFill->SetAttenuationRadius(8500.0f);
	ShallowSunFill->SetInnerConeAngle(58.0f);
	ShallowSunFill->SetOuterConeAngle(78.0f);
	ShallowSunFill->SetCastShadows(false);
	// Channel 1 is reserved for the shelf; the cabin stays on channel 0.
	ShallowSunFill->LightingChannels.bChannel0 = false;
	ShallowSunFill->LightingChannels.bChannel1 = true;
	ShallowSunFill->LightingChannels.bChannel2 = false;
	ShallowSunFill->SetVolumetricScatteringIntensity(0.0f);
	ShallowSunFill->SetVisibility(false);

	// Submarine audio layers
	CabinAmbienceAudio = CreateDefaultSubobject<UAudioComponent>(TEXT("CabinAmbienceAudio"));
	CabinAmbienceAudio->SetupAttachment(SubRoot);
	CabinAmbienceAudio->bAutoActivate = false;
	CabinAmbienceAudio->bAllowSpatialization = false;

	UnderwaterAmbienceAudio = CreateDefaultSubobject<UAudioComponent>(TEXT("UnderwaterAmbienceAudio"));
	UnderwaterAmbienceAudio->SetupAttachment(SubRoot);
	UnderwaterAmbienceAudio->bAutoActivate = false;
	UnderwaterAmbienceAudio->bAllowSpatialization = false;

	OneShotSfxAudio = CreateDefaultSubobject<UAudioComponent>(TEXT("OneShotSfxAudio"));
	OneShotSfxAudio->SetupAttachment(SubRoot);
	OneShotSfxAudio->bAutoActivate = false;
	OneShotSfxAudio->bAllowSpatialization = false;
}

void ASubmarinePawn::BeginPlay()
{
	Super::BeginPlay();

	if (CockpitPivot)
	{
		CockpitPivot->SetRelativeRotation(FRotator(0.0f, CockpitYawOffsetDeg, 0.0f));
	}
	if (HelmMesh)
	{
		HelmMesh->SetRelativeRotation(FRotator(-24.0f, CockpitYawOffsetDeg, 0.0f));
	}

	LoadCockpitAssets();
	HeadingDeg = GetActorRotation().Yaw;
	RegisterInputContext();
}

void ASubmarinePawn::EndPlay(const EEndPlayReason::Type EndPlayReason)
{
	SetUnderwaterVolumetricGuard(false);
	if (ShelfMaterial) ShelfMaterial->SetScalarParameterValue(TEXT("ShelfDaylight"), 0.0f);
	Super::EndPlay(EndPlayReason);
}

void ASubmarinePawn::PossessedBy(AController* NewController)
{
	Super::PossessedBy(NewController);
	RegisterInputContext();
}

void ASubmarinePawn::LoadCockpitAssets()
{
	FAssetRegistryModule& AssetRegistryModule = FModuleManager::LoadModuleChecked<FAssetRegistryModule>(TEXT("AssetRegistry"));
	IAssetRegistry& AssetRegistry = AssetRegistryModule.Get();

	auto MountAllStaticMeshesInFolder = [this, &AssetRegistry](const FName InContentFolder, USceneComponent* TargetParent, const FRotator& LocalRot) -> int32
	{
		TArray<FAssetData> Assets;
		AssetRegistry.GetAssetsByPath(InContentFolder, Assets, true);
		int32 Mounted = 0;

		for (const FAssetData& AssetData : Assets)
		{
			if (UStaticMesh* Mesh = Cast<UStaticMesh>(AssetData.GetAsset()))
			{
				UStaticMeshComponent* Comp = NewObject<UStaticMeshComponent>(this);
				Comp->SetStaticMesh(Mesh);
				Comp->SetCollisionEnabled(ECollisionEnabled::NoCollision);
				Comp->SetCastShadow(false);
				Comp->SetupAttachment(TargetParent);
				Comp->SetRelativeRotation(LocalRot);
				Comp->RegisterComponent();
				++Mounted;
			}
		}
		return Mounted;
	};

	// Mount all 5 Pressure Cabin parts (Canopy, PressureCabin, SuspendedCluster, InstrumentWings, HelmPedestal)
	MountAllStaticMeshesInFolder(FName(TEXT("/Game/Assets/CockpitV2/Cabin")), CockpitPivot, FRotator::ZeroRotator);

	// Mount metallic EdgeWear trim
	MountAllStaticMeshesInFolder(FName(TEXT("/Game/Assets/CockpitV2/EdgeWear")), CockpitPivot, FRotator::ZeroRotator);

	// Mount animated Helm dual-grip yoke (GripAssembly)
	if (HelmMesh && !HelmMesh->GetStaticMesh())
	{
		TArray<FAssetData> HelmAssets;
		AssetRegistry.GetAssetsByPath(FName(TEXT("/Game/Assets/CockpitV2/Helm")), HelmAssets, true);
		for (const FAssetData& AssetData : HelmAssets)
		{
			if (UStaticMesh* Mesh = Cast<UStaticMesh>(AssetData.GetAsset()))
			{
				HelmMesh->SetStaticMesh(Mesh);
				break;
			}
		}
	}

	SplashSound = LoadObject<USoundBase>(nullptr, TEXT("/Game/Assets/Audio/Cockpit/water_splash.water_splash"));
	SonarPingSound = LoadObject<USoundBase>(nullptr, TEXT("/Game/Assets/Audio/Cockpit/sonar_ping.sonar_ping"));
	SwitchClickSound = LoadObject<USoundBase>(nullptr, TEXT("/Game/Assets/Audio/Cockpit/switch_click.switch_click"));

	if (USoundBase* CabinLoop = LoadObject<USoundBase>(nullptr, TEXT("/Game/Assets/Audio/Cockpit/sub_ambience.sub_ambience")))
	{
		CabinAmbienceAudio->SetSound(CabinLoop);
		CabinAmbienceAudio->SetVolumeMultiplier(0.38f);
		CabinAmbienceAudio->Play();
	}

	if (USoundBase* UnderwaterLoop = LoadObject<USoundBase>(nullptr, TEXT("/Game/Assets/Audio/Abyss/underwater_ambience_loop.underwater_ambience_loop")))
	{
		UnderwaterAmbienceAudio->SetSound(UnderwaterLoop);
		UnderwaterAmbienceAudio->SetVolumeMultiplier(0.02f);
		UnderwaterAmbienceAudio->Play();
	}
}

void ASubmarinePawn::BeginSternLaunch(AResearchShip* InMotherShip, const FVector& DropStartCm, const FVector& WaterTargetCm, const FRotator& LaunchYaw)
{
	MotherShip = InMotherShip;
	FindSeabed();
	LaunchStartCm = DropStartCm;
	LaunchTargetCm = WaterTargetCm;
	LaunchElapsed = 0.0f;
	bLaunching = true;
	bSplashPlayed = false;

	VelocityMS = FVector::ZeroVector;
	HeadingDeg = LaunchYaw.Yaw;
	CurrentPitchDeg = 0.0f;
	CurrentRollDeg = 0.0f;
	TargetDrivePitchDeg = 0.0f;
	PendingMouseYawDeg = 0.0f;
	bWasMouseDriving = false;
	bAllStopLatched = false;
	CurrentDepthM = 0.0f;
	LastWaterSurfaceZCm = WaterTargetCm.Z - 55.0f;
	TargetHeadYawDeg = 0.0f;
	TargetHeadPitchDeg = -2.0f;
	HeadYawDeg = 0.0f;
	HeadPitchDeg = -2.0f;
	bWasUnderwater = false;

	SetActorHiddenInGame(false);
	SetActorLocationAndRotation(DropStartCm, LaunchYaw);

	if (CabinAmbienceAudio && CabinAmbienceAudio->Sound && !CabinAmbienceAudio->IsPlaying())
	{
		CabinAmbienceAudio->Play();
	}
	if (UnderwaterAmbienceAudio && UnderwaterAmbienceAudio->Sound && !UnderwaterAmbienceAudio->IsPlaying())
	{
		UnderwaterAmbienceAudio->Play();
	}
}

void ASubmarinePawn::RequestRecoverToShip()
{
	APlayerController* PC = Cast<APlayerController>(GetController());
	AResearchShip* Ship = MotherShip.Get();
	if (!PC || !Ship)
	{
		return;
	}

	bLaunching = false;
	SetUnderwaterVolumetricGuard(false);
	bWasUnderwater = false;
	bWasMouseDriving = false;
	bAllStopLatched = false;
	PendingMouseYawDeg = 0.0f;
	VelocityMS = FVector::ZeroVector;
	if (ShallowSunFill) ShallowSunFill->SetVisibility(false);
	if (ShelfMaterial) ShelfMaterial->SetScalarParameterValue(TEXT("ShelfDaylight"), 0.0f);

	if (CabinAmbienceAudio)
	{
		CabinAmbienceAudio->Stop();
	}
	if (UnderwaterAmbienceAudio)
	{
		UnderwaterAmbienceAudio->Stop();
	}

	SetActorHiddenInGame(true);
	Ship->OnSubmarineRecovered();
	PC->Possess(Ship);
}

void ASubmarinePawn::BuildRuntimeInputMappings()
{
	if (SubMappingContext)
	{
		return;
	}

	SubMappingContext = NewObject<UInputMappingContext>(this, TEXT("IMC_SubmarineRuntime"));

	auto CreateAction = [this](const TCHAR* Name, EInputActionValueType ValueType)
	{
		UInputAction* Action = NewObject<UInputAction>(this, Name);
		Action->ValueType = ValueType;
		return Action;
	};

	IA_Forward = CreateAction(TEXT("IA_SubForward"), EInputActionValueType::Axis1D);
	IA_Yaw = CreateAction(TEXT("IA_SubYaw"), EInputActionValueType::Axis1D);
	IA_Vertical = CreateAction(TEXT("IA_SubVertical"), EInputActionValueType::Axis1D);
	IA_HeadLook = CreateAction(TEXT("IA_SubHeadLook"), EInputActionValueType::Axis2D);
	IA_Boost = CreateAction(TEXT("IA_SubBoost"), EInputActionValueType::Boolean);
	IA_ToggleView = CreateAction(TEXT("IA_SubToggleView"), EInputActionValueType::Boolean);
	IA_ToggleLights = CreateAction(TEXT("IA_SubToggleLights"), EInputActionValueType::Boolean);
	IA_SonarPing = CreateAction(TEXT("IA_SubSonarPing"), EInputActionValueType::Boolean);
	IA_Recover = CreateAction(TEXT("IA_SubRecover"), EInputActionValueType::Boolean);
	IA_RecenterHead = CreateAction(TEXT("IA_SubRecenterHead"), EInputActionValueType::Boolean);
	IA_ToggleHud = CreateAction(TEXT("IA_SubToggleHud"), EInputActionValueType::Boolean);
	IA_TogglePanel = CreateAction(TEXT("IA_SubTogglePanel"), EInputActionValueType::Boolean);
	IA_AllStop = CreateAction(TEXT("IA_SubAllStop"), EInputActionValueType::Boolean);
	IA_TogglePilotMode = CreateAction(TEXT("IA_SubPilotMode"), EInputActionValueType::Boolean);

	auto AddNegatedKey = [this](UInputAction* Action, FKey Key)
	{
		FEnhancedActionKeyMapping& Mapping = SubMappingContext->MapKey(Action, Key);
		Mapping.Modifiers.Add(NewObject<UInputModifierNegate>(SubMappingContext));
	};

	SubMappingContext->MapKey(IA_Forward, EKeys::W);
	SubMappingContext->MapKey(IA_Forward, EKeys::Up);
	AddNegatedKey(IA_Forward, EKeys::S);
	AddNegatedKey(IA_Forward, EKeys::Down);

	SubMappingContext->MapKey(IA_Yaw, EKeys::D);
	SubMappingContext->MapKey(IA_Yaw, EKeys::Right);
	AddNegatedKey(IA_Yaw, EKeys::A);
	AddNegatedKey(IA_Yaw, EKeys::Left);

	// E=Ascend, Q/LeftCtrl=Dive, Space=all stop
	SubMappingContext->MapKey(IA_Vertical, EKeys::E);
	SubMappingContext->MapKey(IA_AllStop, EKeys::SpaceBar);
	SubMappingContext->MapKey(IA_TogglePilotMode, EKeys::F8);
	AddNegatedKey(IA_Vertical, EKeys::Q);
	AddNegatedKey(IA_Vertical, EKeys::LeftControl);

	SubMappingContext->MapKey(IA_HeadLook, EKeys::Mouse2D);
	SubMappingContext->MapKey(IA_Boost, EKeys::LeftShift);
	SubMappingContext->MapKey(IA_ToggleView, EKeys::C);
	SubMappingContext->MapKey(IA_ToggleLights, EKeys::L);
	SubMappingContext->MapKey(IA_SonarPing, EKeys::P);
	SubMappingContext->MapKey(IA_Recover, EKeys::F9);
	SubMappingContext->MapKey(IA_RecenterHead, EKeys::R);
	SubMappingContext->MapKey(IA_ToggleHud, EKeys::H);
	SubMappingContext->MapKey(IA_TogglePanel, EKeys::Tab);
}

void ASubmarinePawn::RegisterInputContext()
{
	BuildRuntimeInputMappings();

	if (APlayerController* PC = Cast<APlayerController>(GetController()))
	{
		if (ULocalPlayer* LocalPlayer = PC->GetLocalPlayer())
		{
			if (UEnhancedInputLocalPlayerSubsystem* InputSubsystem = LocalPlayer->GetSubsystem<UEnhancedInputLocalPlayerSubsystem>())
			{
				InputSubsystem->ClearAllMappings();
				InputSubsystem->AddMappingContext(SubMappingContext, 0);
			}
		}
	}
}

void ASubmarinePawn::SetupPlayerInputComponent(UInputComponent* PlayerInputComponent)
{
	Super::SetupPlayerInputComponent(PlayerInputComponent);

	BuildRuntimeInputMappings();
	RegisterInputContext();

	if (UEnhancedInputComponent* EnhancedInput = Cast<UEnhancedInputComponent>(PlayerInputComponent))
	{
		EnhancedInput->BindAction(IA_Forward, ETriggerEvent::Triggered, this, &ASubmarinePawn::OnForwardInput);
		EnhancedInput->BindAction(IA_Yaw, ETriggerEvent::Triggered, this, &ASubmarinePawn::OnYawInput);
		EnhancedInput->BindAction(IA_Vertical, ETriggerEvent::Triggered, this, &ASubmarinePawn::OnVerticalInput);
		EnhancedInput->BindAction(IA_HeadLook, ETriggerEvent::Triggered, this, &ASubmarinePawn::OnHeadLookInput);
		EnhancedInput->BindAction(IA_Boost, ETriggerEvent::Started, this, &ASubmarinePawn::OnBoostStarted);
		EnhancedInput->BindAction(IA_Boost, ETriggerEvent::Completed, this, &ASubmarinePawn::OnBoostCompleted);
		EnhancedInput->BindAction(IA_ToggleView, ETriggerEvent::Started, this, &ASubmarinePawn::ToggleCockpitViewMode);
		EnhancedInput->BindAction(IA_ToggleLights, ETriggerEvent::Started, this, &ASubmarinePawn::ToggleFloodlights);
		EnhancedInput->BindAction(IA_SonarPing, ETriggerEvent::Started, this, &ASubmarinePawn::TriggerSonarPing);
		EnhancedInput->BindAction(IA_Recover, ETriggerEvent::Started, this, &ASubmarinePawn::RequestRecoverToShip);
		EnhancedInput->BindAction(IA_RecenterHead, ETriggerEvent::Started, this, &ASubmarinePawn::OnRecenterHeadInput);
		EnhancedInput->BindAction(IA_ToggleHud, ETriggerEvent::Started, this, &ASubmarinePawn::OnToggleHudInput);
		EnhancedInput->BindAction(IA_TogglePanel, ETriggerEvent::Started, this, &ASubmarinePawn::OnTogglePanelInput);
		EnhancedInput->BindAction(IA_AllStop, ETriggerEvent::Started, this, &ASubmarinePawn::OnAllStopInput);
		EnhancedInput->BindAction(IA_TogglePilotMode, ETriggerEvent::Started, this, &ASubmarinePawn::TogglePilotMode);
	}
}

void ASubmarinePawn::OnForwardInput(const FInputActionValue& Value)
{
	ForwardInputFrame = FMath::Clamp(Value.Get<float>(), -1.0f, 1.0f);
}

void ASubmarinePawn::OnYawInput(const FInputActionValue& Value)
{
	YawInputFrame = FMath::Clamp(Value.Get<float>(), -1.0f, 1.0f);
}

void ASubmarinePawn::OnVerticalInput(const FInputActionValue& Value)
{
	VerticalInputFrame = FMath::Clamp(Value.Get<float>(), -1.0f, 1.0f);
}

void ASubmarinePawn::OnHeadLookInput(const FInputActionValue& Value)
{
	const APlayerController* PC = Cast<APlayerController>(GetController());
	if (!PC || !PC->IsInputKeyDown(EKeys::RightMouseButton))
	{
		return;
	}

	const FVector2D Look = Value.Get<FVector2D>();
	if (bAssistedPiloting)
	{
		if (bLaunching || bAllStopLatched) return;
		PendingMouseYawDeg += static_cast<float>(Look.X) * MouseDriveSensitivity;
		TargetDrivePitchDeg = FMath::Clamp(TargetDrivePitchDeg + static_cast<float>(Look.Y) * MouseDriveSensitivity, -65.0f, 65.0f);
		return;
	}
	TargetHeadYawDeg = FMath::Clamp(TargetHeadYawDeg + Look.X * HeadLookSensitivity, -72.0f, 72.0f);
	TargetHeadPitchDeg = FMath::Clamp(TargetHeadPitchDeg + Look.Y * HeadLookSensitivity, -40.0f, 44.0f);
}

bool ASubmarinePawn::IsMouseDriveHeld() const
{
	const APlayerController* PC = Cast<APlayerController>(GetController());
	return bAssistedPiloting && PC && PC->IsInputKeyDown(EKeys::RightMouseButton);
}

void ASubmarinePawn::OnAllStopInput()
{
	bAllStopLatched = true;
	PendingMouseYawDeg = 0.0f;
	TargetDrivePitchDeg = CurrentPitchDeg;
	VelocityMS = FVector::ZeroVector;
}

void ASubmarinePawn::TogglePilotMode()
{
	bAssistedPiloting = !bAssistedPiloting;
	bWasMouseDriving = false;
	OnAllStopInput();
	TargetHeadYawDeg = 0.0f;
	TargetHeadPitchDeg = -2.0f;
}

void ASubmarinePawn::OnRecenterHeadInput()
{
	TargetHeadYawDeg = 0.0f;
	TargetHeadPitchDeg = -2.0f;
	if (bAssistedPiloting) TargetDrivePitchDeg = 0.0f;
}

void ASubmarinePawn::OnTogglePanelInput()
{
	if (AResearchShip* Ship = MotherShip.Get())
	{
		Ship->ToggleControlPanel();
	}
}

void ASubmarinePawn::ToggleCockpitViewMode()
{
	bPanoramicView = !bPanoramicView;
	PlayOneShot(SwitchClickSound, 0.55f, bPanoramicView ? 1.12f : 0.92f);
}

void ASubmarinePawn::ToggleFloodlights()
{
	bFloodlightsOn = !bFloodlightsOn;
	if (PortFloodlight)
	{
		PortFloodlight->SetVisibility(bFloodlightsOn);
	}
	if (StarboardFloodlight)
	{
		StarboardFloodlight->SetVisibility(bFloodlightsOn);
	}
	PlayOneShot(SwitchClickSound, 0.65f, bFloodlightsOn ? 1.05f : 0.85f);
}

void ASubmarinePawn::TriggerSonarPing()
{
	SonarPulseAlpha = 1.0f;
	PlayOneShot(SonarPingSound, 0.85f, 1.0f);
}

void ASubmarinePawn::PlayOneShot(USoundBase* Sound, float Volume, float Pitch)
{
	if (Sound && OneShotSfxAudio)
	{
		OneShotSfxAudio->SetSound(Sound);
		OneShotSfxAudio->SetVolumeMultiplier(Volume);
		OneShotSfxAudio->SetPitchMultiplier(Pitch);
		OneShotSfxAudio->Play();
	}
}

void ASubmarinePawn::Tick(float DeltaTime)
{
	Super::Tick(DeltaTime);

	if (IsHidden())
	{
		return;
	}

	const float ClampedDt = FMath::Min(DeltaTime, 0.05f);
	SonarPulseAlpha = FMath::Max(0.0f, SonarPulseAlpha - ClampedDt * 0.45f);

	if (bLaunching)
	{
		UpdateLaunchDrop(ClampedDt);
	}
	else
	{
		UpdateSubmarinePhysics(ClampedDt);
	}

	UpdateCameraAndYoke(ClampedDt);
	UpdateUnderwaterOpticsAndAudio(ClampedDt);

	ForwardInputFrame = 0.0f;
	YawInputFrame = 0.0f;
	VerticalInputFrame = 0.0f;
}

void ASubmarinePawn::UpdateLaunchDrop(float DeltaTime)
{
	LaunchElapsed += DeltaTime;
	const float T = FMath::Clamp(LaunchElapsed / FMath::Max(LaunchDuration, 0.25f), 0.0f, 1.0f);

	// Crane release acceleration into water with soft buoyant cushion at the end
	const float DropEase = (T < 0.72f)
		? FMath::Pow(T / 0.72f, 2.0f) * 1.12f
		: 1.12f - 0.12f * FMath::SmoothStep(0.72f, 1.0f, T);

	if (!bSplashPlayed && T >= 0.68f)
	{
		bSplashPlayed = true;
		PlayOneShot(SplashSound, 0.95f, 1.0f);
	}

	const FVector Pos = FMath::Lerp(LaunchStartCm, LaunchTargetCm, DropEase);
	const float DipPitch = FMath::Sin(T * PI) * -8.5f;
	CurrentPitchDeg = DipPitch;
	CurrentRollDeg = FMath::Sin(T * TWO_PI) * 3.5f;

	SetActorLocationAndRotation(Pos, FRotator(CurrentPitchDeg, HeadingDeg, CurrentRollDeg));

	if (T >= 1.0f)
	{
		bLaunching = false;
	}
}

void ASubmarinePawn::FindSeabed()
{
	SeabedComponent.Reset();
	ShelfMaterial = nullptr;
	if (UWorld* World = GetWorld())
	{
		for (TActorIterator<AStaticMeshActor> It(World); It; ++It)
		{
			if (It->ActorHasTag(FName(TEXT("BeneathSeabed"))))
			{
				SeabedComponent = It->GetStaticMeshComponent();
				if (UStaticMeshComponent* Floor = SeabedComponent.Get())
				{
					Floor->SetLightingChannels(true, true, false);
					ShelfMaterial = Cast<UMaterialInstanceDynamic>(Floor->GetMaterial(0));
					if (!ShelfMaterial) ShelfMaterial = Floor->CreateDynamicMaterialInstance(0);
					if (ShelfMaterial) ShelfMaterial->SetScalarParameterValue(TEXT("ShelfDaylight"), 0.0f);
				}
				break;
			}
		}
	}
}

float ASubmarinePawn::GetSeabedClearanceZ(const FVector& PositionCm) const
{
	// Retain the original deep-water limit outside the generated shelf.
	float MinimumZ = -11600.0f;
	UStaticMeshComponent* Floor = SeabedComponent.Get();
	if (!Floor)
	{
		return MinimumZ;
	}
	const FCollisionQueryParams Params(SCENE_QUERY_STAT(SubSeabed), true);
	// Five point footprint samples keep both bow and flanks above steep banks.
	static const FVector Offsets[] = {
		FVector::ZeroVector, FVector(200,0,0), FVector(-200,0,0),
		FVector(0,200,0), FVector(0,-200,0)
	};
	for (const FVector& Offset : Offsets)
	{
		const FVector Point = PositionCm + Offset;
		FHitResult Hit;
		if (Floor->LineTraceComponent(
			Hit, FVector(Point.X, Point.Y, 1000), FVector(Point.X, Point.Y, -12100), Params))
		{
			MinimumZ = FMath::Max(MinimumZ, static_cast<float>(Hit.ImpactPoint.Z) + 145.0f);
		}
	}
	return MinimumZ;
}

void ASubmarinePawn::UpdateSubmarinePhysics(float DeltaTime)
{
	const UWorld* World = GetWorld();
	if (!World)
	{
		return;
	}

	const FOceanWaveParams WaveParams = MotherShip.IsValid() ? MotherShip->GetOceanWaveParams() : FOceanWaveParams();
	const FVector ActorLocCm = GetActorLocation();
	const FOceanWaveSampler::FSampleResult CenterWave = FOceanWaveSampler::SampleSurfaceHeight(World, ActorLocCm, WaveParams);
	const float WaterSurfaceZCm = CenterWave.SurfaceZ;
	LastWaterSurfaceZCm = WaterSurfaceZCm;
	const float FreeboardTargetZCm = WaterSurfaceZCm + 55.0f;

	// Hold-to-drive: RMB moves along the actual hull attitude; on release
	// preserve the observation attitude and stop instead of coasting past it.
	const bool bMouseHeld = IsMouseDriveHeld();
	const bool bAnyMotionKey = FMath::Abs(ForwardInputFrame) > 0.01f ||
		FMath::Abs(YawInputFrame) > 0.01f || FMath::Abs(VerticalInputFrame) > 0.01f;
	const APlayerController* PC = Cast<APlayerController>(GetController());
	const bool bRightButtonDown = PC && PC->IsInputKeyDown(EKeys::RightMouseButton);
	if (bAllStopLatched && !bRightButtonDown && !bAnyMotionKey &&
		(!PC || !PC->IsInputKeyDown(EKeys::SpaceBar)))
	{
		bAllStopLatched = false;
	}
	const bool bDriving = bMouseHeld && !bAllStopLatched;
	if (bWasMouseDriving && !bDriving)
	{
		TargetDrivePitchDeg = CurrentPitchDeg;
		VelocityMS = FVector::ZeroVector;
	}
	bWasMouseDriving = bDriving;
	const float TurnInput = bAllStopLatched ? 0.0f : YawInputFrame;
	const float MouseTurn = bDriving ? PendingMouseYawDeg : 0.0f;
	PendingMouseYawDeg = 0.0f;
	HeadingDeg = FRotator::NormalizeAxis(HeadingDeg + TurnInput * MaxYawRateDegS * DeltaTime + MouseTurn);
	const FRotator YawRot(0.0f, HeadingDeg, 0.0f);
	const FVector ForwardXY = YawRot.Vector();

	// Keyboard remains usable independently; Q/E override vertical thrust.
	const float Thrust = bAllStopLatched ? 0.0f : (FMath::Abs(ForwardInputFrame) > 0.01f ? ForwardInputFrame : (bDriving ? 1.0f : 0.0f));
	const float Vertical = bAllStopLatched ? 0.0f : VerticalInputFrame;
	const float SpeedCap = MaxForwardSpeedMS * (bBoostHeld ? BoostMultiplier : 1.0f);
	const float SteeringPitch = bAssistedPiloting ? FMath::FInterpTo(CurrentPitchDeg, TargetDrivePitchDeg, DeltaTime, 9.0f) : 0.0f;
	const FVector Direction = FRotator(SteeringPitch, HeadingDeg, 0.0f).Vector();
	const FVector ThrustVel = Direction * (Thrust * SpeedCap);
	const float TargetVerticalVel = FMath::Abs(Vertical) > 0.01f ? Vertical * MaxVerticalSpeedMS :
		FMath::Clamp(static_cast<float>(ThrustVel.Z), -MaxVerticalSpeedMS, MaxVerticalSpeedMS);
	const float Response = bAssistedPiloting ? 6.0f : 2.2f;
	if (bAssistedPiloting && !bDriving && !bAnyMotionKey)
	{
		VelocityMS = FVector::ZeroVector;
	}
	else
	{
		VelocityMS.X = FMath::FInterpTo(VelocityMS.X, ThrustVel.X, DeltaTime, Response);
		VelocityMS.Y = FMath::FInterpTo(VelocityMS.Y, ThrustVel.Y, DeltaTime, Response);
		VelocityMS.Z = FMath::FInterpTo(VelocityMS.Z, TargetVerticalVel, DeltaTime, Response);
	}
	if (bAllStopLatched) VelocityMS = FVector::ZeroVector;

	FVector NextLocCm = ActorLocCm + VelocityMS * (100.0f * DeltaTime);

	// Surface buoyant wave-riding when near waterline and not actively diving
	const bool bNearSurface = (NextLocCm.Z >= WaterSurfaceZCm - 120.0f);
	if (bNearSurface && TargetVerticalVel >= -0.05f)
	{
		const float SmoothZ = FMath::FInterpTo(NextLocCm.Z, FreeboardTargetZCm, DeltaTime, 3.0f);
		NextLocCm.Z = FMath::Min(SmoothZ, FreeboardTargetZCm + 65.0f);
		if (VelocityMS.Z > 0.0f && NextLocCm.Z >= FreeboardTargetZCm)
		{
			VelocityMS.Z = FMath::FInterpTo(VelocityMS.Z, 0.0f, DeltaTime, 5.0f);
		}
	}
	else if (NextLocCm.Z > FreeboardTargetZCm + 40.0f)
	{
		NextLocCm.Z = FreeboardTargetZCm + 40.0f;
	}

	// Prevent tunnelling through the rounded seabed without changing pilot inputs.
	// If a rising bank would intersect the sub, stop horizontal movement rather
	// than abruptly catapulting up the slope. The pilot can then ascend.
	float FloorZ = GetSeabedClearanceZ(NextLocCm);
	if (NextLocCm.Z < FloorZ && FloorZ > ActorLocCm.Z + 15.0f)
	{
		NextLocCm.X = ActorLocCm.X;
		NextLocCm.Y = ActorLocCm.Y;
		VelocityMS.X = 0.0f;
		VelocityMS.Y = 0.0f;
		FloorZ = GetSeabedClearanceZ(NextLocCm);
	}
	if (NextLocCm.Z < FloorZ)
	{
		NextLocCm.Z = FloorZ;
		VelocityMS.Z = FMath::Max(0.0, VelocityMS.Z);
	}

	CurrentDepthM = FMath::Max(0.0f, (WaterSurfaceZCm - NextLocCm.Z) * 0.01f);
	CurrentSpeedMS = VelocityMS.Size();

	// Gentle surface wave pitch/roll (capped <= 9 deg so interior never feels seasick!)
	// Transition smoothly to clean thruster attitude once submerged
	const float SurfaceWeight = FMath::Clamp(1.0f - CurrentDepthM / 4.5f, 0.0f, 1.0f);
	float WavePitchDeg = 0.0f;
	float WaveRollDeg = 0.0f;
	if (SurfaceWeight > 0.02f)
	{
		const FVector RightXY = FRotationMatrix(YawRot).GetScaledAxis(EAxis::Y);
		const float HBow = FOceanWaveSampler::SampleSurfaceHeight(World, NextLocCm + ForwardXY * 220.0f, WaveParams).SurfaceZ;
		const float HStern = FOceanWaveSampler::SampleSurfaceHeight(World, NextLocCm - ForwardXY * 220.0f, WaveParams).SurfaceZ;
		const float HPort = FOceanWaveSampler::SampleSurfaceHeight(World, NextLocCm - RightXY * 160.0f, WaveParams).SurfaceZ;
		const float HStbd = FOceanWaveSampler::SampleSurfaceHeight(World, NextLocCm + RightXY * 160.0f, WaveParams).SurfaceZ;

		WavePitchDeg = FMath::Clamp(FMath::RadiansToDegrees(FMath::Atan2(HBow - HStern, 440.0f)) * 0.55f, -9.0f, 9.0f);
		WaveRollDeg = FMath::Clamp(FMath::RadiansToDegrees(FMath::Atan2(HPort - HStbd, 320.0f)) * 0.55f, -9.0f, 9.0f);
	}

	const float DivePitchDeg = FMath::Clamp(static_cast<float>(VelocityMS.Z) * 3.8f, -18.0f, 18.0f);
	const float TurnBankDeg = FMath::Clamp(-TurnInput * 7.5f - MouseTurn * 0.7f, -9.0f, 9.0f);

	if (bAssistedPiloting)
	{
		// Only blend toward wave attitude while floating idle. Submerged
		// observation holds the actual pitch, including after releasing RMB.
		const bool bSurfaceIdle = bNearSurface && !bDriving && FMath::Abs(Thrust) < 0.01f && FMath::Abs(Vertical) < 0.01f;
		CurrentPitchDeg = bSurfaceIdle ? FMath::FInterpTo(CurrentPitchDeg, WavePitchDeg, DeltaTime, 3.2f) : SteeringPitch;
		CurrentRollDeg = FMath::FInterpTo(CurrentRollDeg, bSurfaceIdle ? WaveRollDeg : TurnBankDeg, DeltaTime, 5.0f);
	}
	else
	{
		const float TargetPitch = FMath::Lerp(DivePitchDeg, WavePitchDeg, SurfaceWeight);
		const float TargetRoll = FMath::Lerp(TurnBankDeg, WaveRollDeg + TurnBankDeg * 0.4f, SurfaceWeight);
		CurrentPitchDeg = FMath::FInterpTo(CurrentPitchDeg, TargetPitch, DeltaTime, 3.2f);
		CurrentRollDeg = FMath::FInterpTo(CurrentRollDeg, TargetRoll, DeltaTime, 3.2f);
	}

	SetActorLocationAndRotation(NextLocCm, FRotator(CurrentPitchDeg, HeadingDeg, CurrentRollDeg));
}

void ASubmarinePawn::UpdateCameraAndYoke(float DeltaTime)
{
	HeadYawDeg = FMath::FInterpTo(HeadYawDeg, bAssistedPiloting ? 0.0f : TargetHeadYawDeg, DeltaTime, 11.0f);
	HeadPitchDeg = FMath::FInterpTo(HeadPitchDeg, bAssistedPiloting ? 0.0f : TargetHeadPitchDeg, DeltaTime, 11.0f);

	if (PilotCamera)
	{
		FVector TargetEye = bPanoramicView ? PanoramicEyeCm : FullCockpitEyeCm;
		TargetEye.X += SeatForeAftTrimCm;
		const float TargetFov = bPanoramicView ? PanoramicFov : FullCockpitFov;
		PilotCamera->SetRelativeLocation(FMath::VInterpTo(PilotCamera->GetRelativeLocation(), TargetEye, DeltaTime, 7.5f));
		PilotCamera->SetFieldOfView(FMath::FInterpTo(PilotCamera->FieldOfView, TargetFov, DeltaTime, 7.5f));
		PilotCamera->SetRelativeRotation(FRotator(HeadPitchDeg, HeadYawDeg, 0.0f));
	}

	if (HelmPivot)
	{
		const float YokeRoll = FMath::Clamp(YawInputFrame * 24.0f, -26.0f, 26.0f);
		const float YokePitch = FMath::Clamp(VerticalInputFrame * 14.0f - (bWasMouseDriving ? 1.0f : ForwardInputFrame) * 6.0f, -16.0f, 16.0f);
		const FRotator CurrentHelmRot = HelmPivot->GetRelativeRotation();
		HelmPivot->SetRelativeRotation(FMath::RInterpTo(CurrentHelmRot, FRotator(YokePitch, 0.0f, YokeRoll), DeltaTime, 8.0f));
	}
}

void ASubmarinePawn::UpdateShallowSunFill(float /*WaterSurfaceZCm*/, float /*Daylight*/)
{
	// Keep the component for later lighting calibration, but completely
	// disable the high-output moving spotlight while isolating the whiteout.
	if (ShallowSunFill) ShallowSunFill->SetVisibility(false);
}

void ASubmarinePawn::SetUnderwaterVolumetricGuard(bool bActive)
{
	// Disable froxel light accumulation during underwater exploration; keep
	// ordinary exponential distance fog. Restore the exact prior setting on
	// surface, recovery or leaving PIE. This isolates a possible whiteout cause.
	IConsoleVariable* Variable = IConsoleManager::Get().FindConsoleVariable(TEXT("r.VolumetricFog"));
	if (!Variable) return;
	if (bActive && SavedVolumetricFog == INDEX_NONE)
	{
		SavedVolumetricFog = Variable->GetInt();
		Variable->Set(0, ECVF_SetByCode);
	}
	else if (!bActive && SavedVolumetricFog != INDEX_NONE)
	{
		Variable->Set(SavedVolumetricFog, ECVF_SetByCode);
		SavedVolumetricFog = INDEX_NONE;
	}
}

void ASubmarinePawn::UpdateUnderwaterOpticsAndAudio(float DeltaTime)
{
	const bool bUnderwaterNow = (CurrentDepthM > 0.35f);
	SetUnderwaterVolumetricGuard(bUnderwaterNow);
	const float Immersion = FMath::SmoothStep(0.1f, 1.8f, CurrentDepthM);
	float Daylight = 1.0f;
	if (const AResearchShip* Ship = MotherShip.Get())
	{
		switch (Ship->GetOceanMood())
		{
		case EOceanMoodPreset::GoldenMorning: Daylight = 0.85f; break;
		case EOceanMoodPreset::TropicalNoon: Daylight = 1.0f; break;
		case EOceanMoodPreset::DramaticSunset: Daylight = 0.36f; break;
		case EOceanMoodPreset::HeavyStormFog: Daylight = 0.18f; break;
		case EOceanMoodPreset::MoonlitNight: Daylight = 0.0f; break;
		default: break;
		}
		Daylight *= FMath::Lerp(0.45f, 1.0f, FMath::SmoothStep(2.0f, 24.0f, Ship->GetSunElevationDeg()));
	}
	UpdateShallowSunFill(LastWaterSurfaceZCm, Daylight);
	if (ShelfMaterial)
	{
		const float CameraDepthFade = 1.0f - FMath::SmoothStep(22.0f, 75.0f, CurrentDepthM);
		// Keep the artist's 0–6 control, but map it to a bounded ambient
		// term rather than letting the floor become a giant light emitter.
		const float SafeAmbient = FMath::Clamp(ShelfDaylightStrength * 0.12f, 0.0f, 0.72f);
		ShelfMaterial->SetScalarParameterValue(TEXT("ShelfDaylight"), SafeAmbient * Daylight * CameraDepthFade * Immersion);
	}

	// Audio crossfade across the waterline + subtle depth pitch drop
	if (UnderwaterAmbienceAudio && UnderwaterAmbienceAudio->IsPlaying())
	{
		const float SubBlend = FMath::Clamp((CurrentDepthM - 0.1f) / 2.2f, 0.0f, 1.0f);
		const float DepthPitch = FMath::Lerp(1.0f, 0.78f, FMath::Clamp(CurrentDepthM / 110.0f, 0.0f, 1.0f));
		UnderwaterAmbienceAudio->SetVolumeMultiplier(FMath::FInterpTo(UnderwaterAmbienceAudio->VolumeMultiplier, FMath::Lerp(0.02f, 0.78f, SubBlend), DeltaTime, 3.0f));
		UnderwaterAmbienceAudio->SetPitchMultiplier(FMath::FInterpTo(UnderwaterAmbienceAudio->PitchMultiplier, DepthPitch, DeltaTime, 2.0f));
	}

	// Dynamic depth-graded underwater fog optics (restores surface weather cleanly on breach!)
	if (bUnderwaterNow)
	{
		if (UWorld* World = GetWorld())
		{
			const float DepthT = FMath::SmoothStep(18.0f, 95.0f, CurrentDepthM);
			// Keep the sunlit shelf clear enough to see dunes 20+ m away.
			// Color is inscattering, not an opaque blue tint on the window.
			const FLinearColor ShallowTurquoise = FMath::Lerp(
				FLinearColor(0.012f, 0.045f, 0.075f),
				FLinearColor(0.025f, 0.12f, 0.16f), Daylight);
			const FLinearColor DeepAbyssBlue(0.004f, 0.012f, 0.027f);
			const FLinearColor UnderwaterFogColor = FMath::Lerp(ShallowTurquoise, DeepAbyssBlue, DepthT);
			const float ShallowDensity = FMath::Lerp(0.008f, 0.0018f, Daylight);
			const float UnderwaterDensity = FMath::Lerp(ShallowDensity, 0.058f, DepthT);

			for (TActorIterator<AExponentialHeightFog> It(World); It; ++It)
			{
				if (UExponentialHeightFogComponent* FogComp = It->GetComponent())
				{
					FogComp->SetFogDensity(UnderwaterDensity);
					FogComp->SetFogInscatteringColor(UnderwaterFogColor);
					break;
				}
			}
		}
	}
	else if (bWasUnderwater && MotherShip.IsValid())
	{
		// Breached back onto the surface -> restore surface weather fog & sun lighting
		MotherShip->RestoreSurfaceAtmosphere();
	}

	bWasUnderwater = bUnderwaterNow;
}

float ASubmarinePawn::GetHeadingDegrees() const
{
	float H = FMath::Fmod(HeadingDeg + 360.0f, 360.0f);
	if (H < 0.0f)
	{
		H += 360.0f;
	}
	return H;
}

float ASubmarinePawn::GetDistanceToShipMeters() const
{
	if (const AResearchShip* Ship = MotherShip.Get())
	{
		return FVector::Dist(GetActorLocation(), Ship->GetActorLocation()) * 0.01f;
	}
	return 0.0f;
}
