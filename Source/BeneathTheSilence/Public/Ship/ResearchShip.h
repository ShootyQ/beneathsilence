#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Pawn.h"
#include "InputActionValue.h"
#include "Ocean/OceanWaveSampler.h"
#include "ResearchShip.generated.h"

class ASubmarinePawn;
class UAudioComponent;
class UCameraComponent;
class UInputAction;
class UInputMappingContext;
class UPointLightComponent;
class USceneComponent;
class USoundBase;
class USpringArmComponent;
class UStaticMesh;
class UStaticMeshComponent;

UENUM(BlueprintType)
enum class EOceanMoodPreset : uint8
{
	GoldenMorning  UMETA(DisplayName = "Golden Morning"),
	TropicalNoon   UMETA(DisplayName = "Tropical Noon"),
	DramaticSunset UMETA(DisplayName = "Dramatic Sunset"),
	HeavyStormFog  UMETA(DisplayName = "Heavy Storm Fog"),
	MoonlitNight   UMETA(DisplayName = "Moonlit Night")
};

/**
 * R/V Savvy — 36.3 m, 380-metric-ton oceanographic research vessel with a
 * 6-DOF sub-stepped rigid-body hydrodynamic hull simulator (12 Archimedes
 * buoyancy cells, real mass/inertia tensor, directional keel drag, metacentric
 * righting moment, propeller/rudder forces, and bow wave-slam feedback),
 * horizon-stabilized cinema camera, and stern submarine launch/recovery (F9).
 */
UCLASS(Blueprintable)
class BENEATHTHESILENCE_API AResearchShip : public APawn
{
	GENERATED_BODY()

public:
	AResearchShip();

	virtual void Tick(float DeltaTime) override;
	virtual void SetupPlayerInputComponent(UInputComponent* PlayerInputComponent) override;
	virtual void PossessedBy(AController* NewController) override;

	UFUNCTION(BlueprintCallable, Category = "Ship|Audio")
	void SetDieselLoopSound(USoundBase* NewSound);

	UFUNCTION(BlueprintCallable, Category = "Ship|Mesh")
	void SetShipStaticMesh(UStaticMesh* NewMesh);

	/** Launches Cockpit 07 v2 off R/V Savvy's stern A-frame and transfers player control. */
	UFUNCTION(BlueprintCallable, Category = "Ship|Submarine")
	void LaunchSubmarine();

	/** Called by ASubmarinePawn when recovering back aboard R/V Savvy. */
	void OnSubmarineRecovered();

	/** Re-applies current surface weather/fog/sun lighting (used when surfacing from sub). */
	void RestoreSurfaceAtmosphere();

	// --- Live Ocean & Atmosphere Controls ---

	UFUNCTION(BlueprintCallable, Category = "Ocean|Waves")
	void SetSeaState(EOceanSeaState NewSeaState);

	UFUNCTION(BlueprintCallable, Category = "Ocean|Waves")
	void SetWaveHeightScale(float NewScale);

	UFUNCTION(BlueprintCallable, Category = "Ocean|Waves")
	void SetWindDirectionDeg(float NewWindDeg);

	UFUNCTION(BlueprintCallable, Category = "Ocean|Atmosphere")
	void CycleOceanMood();

	UFUNCTION(BlueprintCallable, Category = "Ocean|Atmosphere")
	void ApplyOceanMood(EOceanMoodPreset Preset);

	UFUNCTION(BlueprintCallable, Category = "Ocean|Atmosphere")
	void SetFogDensity(float NewFogDensity);

	UFUNCTION(BlueprintCallable, Category = "Ocean|Atmosphere")
	void SetSunElevationDeg(float NewElevationDeg);

	// --- Live Vessel Physics Controls ---

	UFUNCTION(BlueprintCallable, Category = "Ship|Physics")
	void SetVesselMassTonnes(float NewMassTonnes);

	UFUNCTION(BlueprintCallable, Category = "Ship|Physics")
	void SetKeelStability(float NewStability);

	UFUNCTION(BlueprintCallable, Category = "Ship|Physics")
	void SetWaterlineOffsetCm(float NewOffsetCm);

	// --- Telemetry Getters ---

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	float GetSpeedKnots() const { return ForwardSpeedMS * 1.94384f; }

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	float GetHeadingDegrees() const;

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	float GetThrottleNormalized() const { return Throttle; }

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	float GetWaveElevationMeters() const { return ShipPosM.Z; }

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	float GetPitchDegrees() const { return CurrentPitchDeg; }

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	float GetRollDegrees() const { return CurrentRollDeg; }

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	float GetBowSlamG() const { return CurrentBowSlamG; }

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	float GetSubmergedHullPercent() const { return SubmergedHullFraction * 100.0f; }

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	bool IsUsingWaterPlugin() const { return bLastSampleFromWaterPlugin; }

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	FString GetOceanMoodName() const;

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	FString GetSeaStateName() const { return FOceanWaveSampler::GetSeaStateDisplayName(OceanParams.SeaState); }

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	float GetEstimatedWaveHeightMeters() const { return FOceanWaveSampler::GetEstimatedSignificantWaveHeightMeters(OceanParams); }

	const FOceanWaveParams& GetOceanWaveParams() const { return OceanParams; }

	EOceanSeaState GetSeaState() const { return OceanParams.SeaState; }
	float GetWaveHeightScale() const { return OceanParams.WaveHeightScale; }
	float GetWindDirectionDeg() const { return OceanParams.WindDirectionDeg; }
	EOceanMoodPreset GetOceanMood() const { return CurrentMood; }
	float GetFogDensity() const { return CurrentFogDensity; }
	float GetSunElevationDeg() const { return CurrentSunElevationDeg; }
	float GetSunYawDeg() const { return CurrentSunYawDeg; }
	float GetVesselMassTonnes() const { return VesselMassTonnes; }
	float GetKeelStability() const { return KeelStability; }
	float GetWaterlineOffsetCm() const { return WaterlineOffsetCm; }

	UFUNCTION(BlueprintPure, Category = "Ship|HUD")
	bool IsHudVisible() const { return bShowHud; }

	UFUNCTION(BlueprintPure, Category = "Ship|HUD")
	bool IsControlPanelOpen() const { return bControlPanelOpen; }

	UFUNCTION(BlueprintCallable, Category = "Ship|HUD")
	void ToggleControlPanel() { bControlPanelOpen = !bControlPanelOpen; }

	// --- Components ---

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Ship|Components")
	TObjectPtr<USceneComponent> RootPivot;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Ship|Components")
	TObjectPtr<USceneComponent> ModelPivot;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Ship|Components")
	TObjectPtr<UStaticMeshComponent> ShipMesh;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Ship|Components")
	TObjectPtr<USpringArmComponent> CameraBoom;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Ship|Components")
	TObjectPtr<UCameraComponent> OrbitCamera;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Ship|Components")
	TObjectPtr<UAudioComponent> DieselAudioComponent;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Ship|Lights")
	TObjectPtr<UPointLightComponent> PortNavLight;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Ship|Lights")
	TObjectPtr<UPointLightComponent> StarboardNavLight;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Ship|Lights")
	TObjectPtr<UPointLightComponent> MastheadLight;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Ship|Lights")
	TObjectPtr<UPointLightComponent> AftDeckFlood;

	// --- Hull Alignment & Physical Vessel Specs ---

	/** Raises or lowers the imported ship mesh relative to physics hull origin (cm). */
	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Hull", meta = (ClampMin = "-600.0", ClampMax = "600.0"))
	float WaterlineOffsetCm = 265.0f;

	/** Rotates the imported ship mesh around Z so the bow aligns with Actor +X forward. */
	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Hull")
	float MeshYawOffsetDeg = 180.0f;

	/** Displacement mass in metric tons (380 t = authentic 36m steel research vessel). */
	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Physics", meta = (ClampMin = "100.0", ClampMax = "1200.0"))
	float VesselMassTonnes = 380.0f;

	/** Metacentric keel ballast righting multiplier (higher = stiffer roll recovery). */
	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Physics", meta = (ClampMin = "0.35", ClampMax = "2.5"))
	float KeelStability = 1.0f;

	/** Maximum main diesel thrust in kilonewtons (~16 knots steady-state at 380 t). */
	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Propulsion")
	float MaxAheadThrustKN = 440.0f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Propulsion")
	float MaxAsternThrustKN = 210.0f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Propulsion")
	float ThrottleRate = 0.55f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Propulsion")
	float RudderResponse = 2.0f;

	// --- Camera ---

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Camera")
	float MinCameraDistanceCm = 1800.0f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Camera")
	float MaxCameraDistanceCm = 12000.0f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Camera")
	float CameraOrbitSensitivity = 1.8f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Camera")
	float CameraZoomStepCm = 450.0f;

	// --- Audio & Atmosphere ---

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Audio")
	TObjectPtr<USoundBase> DieselLoopSound;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ocean|Atmosphere")
	EOceanMoodPreset CurrentMood = EOceanMoodPreset::GoldenMorning;

protected:
	virtual void BeginPlay() override;
	virtual void OnConstruction(const FTransform& Transform) override;

private:
	void BuildRuntimeInputMappings();
	void RegisterInputContext();

	void OnThrottleInput(const FInputActionValue& Value);
	void OnSteerInput(const FInputActionValue& Value);
	void OnAllStopInput();
	void OnOrbitLookInput(const FInputActionValue& Value);
	void OnZoomInput(const FInputActionValue& Value);
	void OnToggleHudInput();
	void OnTogglePanelInput();
	void OnWaveScaleDownInput();
	void OnWaveScaleUpInput();

	template <EOceanSeaState Preset>
	void OnSelectSeaStateHotkey()
	{
		SetSeaState(Preset);
	}

	void StepRigidBodyHydrodynamics(float SubDt);
	void UpdateDieselAudio(float DeltaTime);
	void ApplySunAndFogToWorld();
	void SetMaritimeLightsFactor(float Factor);
	void SyncOceanWavesToWorld();

	// Runtime Enhanced Input assets
	UPROPERTY(Transient)
	TObjectPtr<UInputMappingContext> RuntimeMappingContext;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_Throttle;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_Steer;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_AllStop;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_OrbitLook;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_Zoom;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_CycleMood;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_ToggleHud;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_TogglePanel;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_WaveDown;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_WaveUp;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_SeaState1;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_SeaState2;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_SeaState3;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_SeaState4;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_SeaState5;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_SeaState6;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_LaunchSub;

	UPROPERTY(Transient)
	TWeakObjectPtr<ASubmarinePawn> SpawnedSubmarine;

	// Live Ocean & Atmosphere state
	FOceanWaveParams OceanParams;
	float CurrentFogDensity = 0.007f;
	float CurrentSunElevationDeg = 22.0f;
	float CurrentSunYawDeg = -50.0f;
	float CurrentSunIntensity = 9.5f;
	FLinearColor CurrentSunColor = FLinearColor(1.0f, 0.91f, 0.78f);
	FLinearColor CurrentFogColor = FLinearColor(0.42f, 0.55f, 0.66f);

	// Helm controls
	float ThrottleInputFrame = 0.0f;
	float SteerInputFrame = 0.0f;
	float Throttle = 0.0f;
	float Rudder = 0.0f;

	// True 6-DOF Rigid-Body state (SI units: meters, m/s, rad/s)
	TArray<TWeakObjectPtr<UStaticMeshComponent>> ShoreTiles;
	FVector ShipPosM = FVector::ZeroVector;
	FQuat ShipQuat = FQuat::Identity;
	FVector LinearVelMS = FVector::ZeroVector;
	FVector AngularVelLocalRad = FVector::ZeroVector;

	// Telemetry caches
	float ForwardSpeedMS = 0.0f;
	float CurrentPitchDeg = 0.0f;
	float CurrentRollDeg = 0.0f;
	float SubmergedHullFraction = 0.5f;
	float CurrentBowSlamG = 0.0f;
	bool bBowWasAirborne = false;
	bool bLastSampleFromWaterPlugin = false;
	bool bSyncedInitialWaves = false;

	// Horizon-stabilized orbit camera state (decoupled from ship roll, pitch & wave slam)
	FVector StabilizedCameraAnchorCm = FVector(0.0f, 0.0f, 520.0f);
	float TargetOrbitYawDeg = -145.0f;
	float TargetOrbitPitchDeg = -16.0f;
	float CurrentOrbitYawDeg = -145.0f;
	float CurrentOrbitPitchDeg = -16.0f;
	float TargetArmLengthCm = 4600.0f;

	bool bShowHud = true;
	bool bControlPanelOpen = true;
};
