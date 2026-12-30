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
#include "EngineUtils.h"
#include "EnhancedInputComponent.h"
#include "EnhancedInputSubsystems.h"
#include "GameFramework/PlayerController.h"
#include "InputAction.h"
#include "InputCoreTypes.h"
#include "InputMappingContext.h"
#include "InputModifiers.h"
#include "Modules/ModuleManager.h"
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
		Spot->SetVolumetricScatteringIntensity(4.5f);
		Spot->SetCastShadows(false);
		return Spot;
	};

	PortFloodlight = CreateFloodlight(TEXT("PortFloodlight"), -78.0f);
	StarboardFloodlight = CreateFloodlight(TEXT("StarboardFloodlight"), 78.0f);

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
	bWasUnderwater = false;
	VelocityMS = FVector::ZeroVector;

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

	// E / Space = Ascend/Surface, Q / LeftCtrl = Dive
	SubMappingContext->MapKey(IA_Vertical, EKeys::E);
	SubMappingContext->MapKey(IA_Vertical, EKeys::SpaceBar);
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
	TargetHeadYawDeg = FMath::Clamp(TargetHeadYawDeg + Look.X * HeadLookSensitivity, -72.0f, 72.0f);
	TargetHeadPitchDeg = FMath::Clamp(TargetHeadPitchDeg + Look.Y * HeadLookSensitivity, -40.0f, 44.0f);
}

void ASubmarinePawn::OnRecenterHeadInput()
{
	TargetHeadYawDeg = 0.0f;
	TargetHeadPitchDeg = -2.0f;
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
	if (UWorld* World = GetWorld())
	{
		for (TActorIterator<AStaticMeshActor> It(World); It; ++It)
		{
			if (It->ActorHasTag(FName(TEXT("BeneathSeabed"))))
			{
				SeabedComponent = It->GetStaticMeshComponent();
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
	const float FreeboardTargetZCm = WaterSurfaceZCm + 55.0f;

	// Heading yaw
	HeadingDeg = FRotator::NormalizeAxis(HeadingDeg + YawInputFrame * MaxYawRateDegS * DeltaTime);
	const FRotator YawRot(0.0f, HeadingDeg, 0.0f);
	const FVector ForwardXY = YawRot.Vector();

	// Target thruster velocity
	const float SpeedCap = MaxForwardSpeedMS * (bBoostHeld ? BoostMultiplier : 1.0f);
	const FVector TargetHorizontalVel = ForwardXY * (ForwardInputFrame * SpeedCap);
	const float TargetVerticalVel = VerticalInputFrame * MaxVerticalSpeedMS;

	VelocityMS.X = FMath::FInterpTo(VelocityMS.X, TargetHorizontalVel.X, DeltaTime, 2.2f);
	VelocityMS.Y = FMath::FInterpTo(VelocityMS.Y, TargetHorizontalVel.Y, DeltaTime, 2.2f);
	VelocityMS.Z = FMath::FInterpTo(VelocityMS.Z, TargetVerticalVel, DeltaTime, 2.6f);

	FVector NextLocCm = ActorLocCm + VelocityMS * (100.0f * DeltaTime);

	// Surface buoyant wave-riding when near waterline and not actively diving
	const bool bNearSurface = (NextLocCm.Z >= WaterSurfaceZCm - 120.0f);
	if (bNearSurface && VerticalInputFrame >= -0.05f)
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

	const float DivePitchDeg = FMath::Clamp(VelocityMS.Z * 3.8f, -18.0f, 18.0f);
	const float TurnBankDeg = FMath::Clamp(-YawInputFrame * 7.5f, -9.0f, 9.0f);

	const float TargetPitch = FMath::Lerp(DivePitchDeg, WavePitchDeg, SurfaceWeight);
	const float TargetRoll = FMath::Lerp(TurnBankDeg, WaveRollDeg + TurnBankDeg * 0.4f, SurfaceWeight);

	CurrentPitchDeg = FMath::FInterpTo(CurrentPitchDeg, TargetPitch, DeltaTime, 3.2f);
	CurrentRollDeg = FMath::FInterpTo(CurrentRollDeg, TargetRoll, DeltaTime, 3.2f);

	SetActorLocationAndRotation(NextLocCm, FRotator(CurrentPitchDeg, HeadingDeg, CurrentRollDeg));
}

void ASubmarinePawn::UpdateCameraAndYoke(float DeltaTime)
{
	HeadYawDeg = FMath::FInterpTo(HeadYawDeg, TargetHeadYawDeg, DeltaTime, 11.0f);
	HeadPitchDeg = FMath::FInterpTo(HeadPitchDeg, TargetHeadPitchDeg, DeltaTime, 11.0f);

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
		const float YokePitch = FMath::Clamp(VerticalInputFrame * 14.0f - ForwardInputFrame * 6.0f, -16.0f, 16.0f);
		const FRotator CurrentHelmRot = HelmPivot->GetRelativeRotation();
		HelmPivot->SetRelativeRotation(FMath::RInterpTo(CurrentHelmRot, FRotator(YokePitch, 0.0f, YokeRoll), DeltaTime, 8.0f));
	}
}

void ASubmarinePawn::UpdateUnderwaterOpticsAndAudio(float DeltaTime)
{
	const bool bUnderwaterNow = (CurrentDepthM > 0.35f);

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
			const float DepthT = FMath::Clamp(CurrentDepthM / 95.0f, 0.0f, 1.0f);
			const FLinearColor ShallowTurquoise(0.03f, 0.24f, 0.34f);
			const FLinearColor DeepAbyssBlue(0.004f, 0.022f, 0.055f);
			const FLinearColor UnderwaterFogColor = FMath::Lerp(ShallowTurquoise, DeepAbyssBlue, DepthT);
			const float UnderwaterDensity = FMath::Lerp(0.024f, 0.058f, DepthT);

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

