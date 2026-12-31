#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Pawn.h"
#include "InputActionValue.h"
#include "SubmarinePawn.generated.h"

class AResearchShip;
class UAudioComponent;
class UCameraComponent;
class UInputAction;
class UInputMappingContext;
class UMaterialInstanceDynamic;
class UMaterialParameterCollection;
class UPointLightComponent;
class USceneComponent;
class USoundBase;
class USpotLightComponent;
class UStaticMesh;
class UStaticMeshComponent;

/**
 * Cockpit 07 v2 — Strictly first-person deep-sea research submersible.
 * Launches off R/V Savvy's stern A-frame (F9) with crane drop & splash,
 * rides live UE 5.9 WaterBodyOcean surface swells, dives seamlessly underwater
 * with volumetric floodlights, depth-graded ocean optics, sonar ping, and
 * animated dual-grip helm yoke.
 */
UCLASS(Blueprintable)
class BENEATHTHESILENCE_API ASubmarinePawn : public APawn
{
	GENERATED_BODY()

public:
	ASubmarinePawn();

	virtual void Tick(float DeltaTime) override;
	virtual void SetupPlayerInputComponent(UInputComponent* PlayerInputComponent) override;
	virtual void PossessedBy(AController* NewController) override;

	/** Initiates crane-drop launch sequence off R/V Savvy's stern. */
	void BeginSternLaunch(AResearchShip* InMotherShip, const FVector& DropStartCm, const FVector& WaterTargetCm, const FRotator& LaunchYaw);

	/** Recovers submersible back aboard R/V Savvy and returns player control. */
	UFUNCTION(BlueprintCallable, Category = "Submarine")
	void RequestRecoverToShip();

	UFUNCTION(BlueprintCallable, Category = "Submarine|Camera")
	void ToggleCockpitViewMode();

	UFUNCTION(BlueprintCallable, Category = "Submarine|Camera")
	void SetSeatForeAftOffsetCm(float NewOffsetCm) { SeatForeAftTrimCm = FMath::Clamp(NewOffsetCm, -45.0f, 45.0f); }

	UFUNCTION(BlueprintPure, Category = "Submarine|Camera")
	float GetSeatForeAftOffsetCm() const { return SeatForeAftTrimCm; }

	UFUNCTION(BlueprintCallable, Category = "Submarine|Lights")
	void ToggleFloodlights();

	UFUNCTION(BlueprintCallable, Category = "Submarine|Sonar")
	void TriggerSonarPing();

	UFUNCTION(BlueprintCallable, Category = "Submarine|Engine")
	void ToggleEngine();

	UFUNCTION(BlueprintPure, Category = "Submarine|Engine")
	bool IsEngineRunning() const { return bEngineRunning; }

	bool IsMantaView() const { return bMantaView; }
	bool IsMantaPanelOpen() const { return bMantaPanelOpen; }
	void ToggleMantaPanel() { bMantaPanelOpen = !bMantaPanelOpen; }
	const TArray<float>& GetMantaProfile() const { return MantaProfile; }

	// --- Telemetry Getters ---

	UFUNCTION(BlueprintPure, Category = "Submarine|Telemetry")
	float GetDepthMeters() const { return CurrentDepthM; }

	UFUNCTION(BlueprintPure, Category = "Submarine|Telemetry")
	float GetPressureAtm() const { return 1.0f + FMath::Max(CurrentDepthM, 0.0f) * 0.1f; }

	UFUNCTION(BlueprintPure, Category = "Submarine|Telemetry")
	float GetSpeedKnots() const { return CurrentSpeedMS * 1.94384f; }

	UFUNCTION(BlueprintPure, Category = "Submarine|Telemetry")
	float GetHeadingDegrees() const;

	UFUNCTION(BlueprintPure, Category = "Submarine|Telemetry")
	float GetPitchDegrees() const { return CurrentPitchDeg; }

	UFUNCTION(BlueprintPure, Category = "Submarine|Telemetry")
	float GetRollDegrees() const { return CurrentRollDeg; }

	UFUNCTION(BlueprintPure, Category = "Submarine|Telemetry")
	bool AreFloodlightsOn() const { return bFloodlightsOn; }

	UFUNCTION(BlueprintPure, Category = "Submarine|Telemetry")
	bool IsPanoramicView() const { return bPanoramicView; }

	UFUNCTION(BlueprintPure, Category = "Submarine|Telemetry")
	bool IsLaunching() const { return bLaunching; }

	bool IsAssistedPiloting() const { return bAssistedPiloting; }

	float GetShelfDaylightStrength() const { return ShelfDaylightStrength; }
	void SetShelfDaylightStrength(float Value) { ShelfDaylightStrength = FMath::Clamp(Value, 0.0f, 6.0f); }

	UFUNCTION(BlueprintPure, Category = "Submarine|Telemetry")
	float GetDistanceToShipMeters() const;

	UFUNCTION(BlueprintPure, Category = "Submarine|Telemetry")
	float GetSonarPulseAlpha() const { return SonarPulseAlpha; }

	UFUNCTION(BlueprintPure, Category = "Submarine|HUD")
	bool IsHudVisible() const { return bShowHud; }

	AResearchShip* GetMotherShip() const { return MotherShip.Get(); }

	// --- Components ---

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Submarine|Components")
	TObjectPtr<USceneComponent> SubRoot;

	/** Rotates imported glTF Cockpit 07 v2 (+90 deg yaw aligns glTF -Z bow window to UE +X forward). */
	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Submarine|Components")
	TObjectPtr<USceneComponent> CockpitPivot;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Submarine|Components")
	TObjectPtr<UStaticMeshComponent> PressureCabinMesh;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Submarine|Components")
	TObjectPtr<UStaticMeshComponent> HardwareMesh;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Submarine|Components")
	TObjectPtr<UStaticMeshComponent> EdgeWearMesh;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Submarine|Components")
	TObjectPtr<USceneComponent> HelmPivot;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Submarine|Components")
	TObjectPtr<UStaticMeshComponent> HelmMesh;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Submarine|Components")
	TObjectPtr<UCameraComponent> PilotCamera;

	// Interior & Exterior Lighting
	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Submarine|Lights")
	TObjectPtr<UPointLightComponent> CabinOverheadLight;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Submarine|Lights")
	TObjectPtr<UPointLightComponent> ConsoleGlowLight;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Submarine|Lights")
	TObjectPtr<USpotLightComponent> PortFloodlight;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Submarine|Lights")
	TObjectPtr<USpotLightComponent> StarboardFloodlight;

	// Local approximation of light transmitted through the water surface.
	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Submarine|Lights")
	TObjectPtr<USpotLightComponent> ShallowSunFill;

	// Audio
	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Submarine|Audio")
	TObjectPtr<UAudioComponent> CabinAmbienceAudio;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Submarine|Audio")
	TObjectPtr<UAudioComponent> EngineAudio;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Submarine|Audio")
	TObjectPtr<UAudioComponent> UnderwaterAmbienceAudio;

	UPROPERTY(VisibleAnywhere, BlueprintReadOnly, Category = "Submarine|Audio")
	TObjectPtr<UAudioComponent> OneShotSfxAudio;

	// --- Tunables ---

	/** Yaw alignment offset for imported Cockpit v2 GLB meshes (default +90 deg maps glTF -Z bow to UE +X). */
	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Submarine|Cockpit")
	float CockpitYawOffsetDeg = 90.0f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Submarine|Piloting")
	float MaxForwardSpeedMS = 8.5f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Submarine|Piloting")
	float BoostMultiplier = 1.65f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Submarine|Piloting")
	float MaxVerticalSpeedMS = 4.2f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Submarine|Piloting")
	float MaxYawRateDegS = 54.0f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Submarine|Piloting")
	float HeadLookSensitivity = 1.35f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Submarine|Piloting")
	float MouseDriveSensitivity = 0.20f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Submarine|Lighting")
	float ShallowSunFillCandelas = 0.0f; // Disabled until water optics are calibrated.

	// Artistic diffuse daylight term on the sand material, not a light source.
	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Submarine|Lighting")
	float ShelfDaylightStrength = 2.5f;

	// Visual-only thruster wash; no changes to buoyancy or global fog.
	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Submarine|Sediment")
	bool bEnableSediment = true;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Submarine|Sediment", meta=(ClampMin="0.0", ClampMax="2.0"))
	float SedimentStrength = 1.0f;

protected:
	virtual void BeginPlay() override;
	virtual void EndPlay(const EEndPlayReason::Type EndPlayReason) override;

private:
	void LoadCockpitAssets();
	void BuildRuntimeInputMappings();
	void RegisterInputContext();

	void OnForwardInput(const FInputActionValue& Value);
	void OnYawInput(const FInputActionValue& Value);
	void OnVerticalInput(const FInputActionValue& Value);
	void OnHeadLookInput(const FInputActionValue& Value);
	void OnBoostStarted() { bBoostHeld = true; }
	void OnBoostCompleted() { bBoostHeld = false; }
	void OnRecenterHeadInput();
	void OnAllStopInput();
	void TogglePilotMode();
	bool IsMouseDriveHeld() const;
	void UpdateShallowSunFill(float WaterSurfaceZCm, float Daylight);
	void SetUnderwaterVolumetricGuard(bool bActive);
	void OnToggleHudInput() { bShowHud = !bShowHud; }
	void OnTogglePanelInput();

	void UpdateLaunchDrop(float DeltaTime);
	void UpdateSubmarinePhysics(float DeltaTime);
	float GetSeabedClearanceZ(const FVector& PositionCm) const;
	void FindSeabed();
	void UpdateSediment(float DeltaTime, float Drive, const FVector& WashDirection);
	void ClearSediment();
	bool InitSediment();

	struct FSedimentPuff
	{
		TWeakObjectPtr<UStaticMeshComponent> Card;
		FVector Position = FVector::ZeroVector;
		FVector Velocity = FVector::ZeroVector;
		float Age = 0.0f;
		float Life = 0.0f;
		float StartSize = 100.0f;
		float Strength = 0.0f;
		float Twist = 0.0f;
	};
	TArray<FSedimentPuff> SedimentPuffs;
	bool bSedimentInitAttempted = false;
	float SedimentSpawnBudget = 0.0f;
	float SedimentSampleTimer = 0.0f;
	float SedimentProximity = 0.0f;
	void UpdateCameraAndYoke(float DeltaTime);
	void UpdateUnderwaterOpticsAndAudio(float DeltaTime);
	void UpdateSubmarineWaterMask(bool bActive);
	void PlayOneShot(USoundBase* Sound, float Volume = 0.85f, float Pitch = 1.0f);

	// Runtime Enhanced Input assets
	UPROPERTY(Transient)
	TObjectPtr<UInputMappingContext> SubMappingContext;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_Forward;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_Yaw;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_Vertical;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_HeadLook;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_Boost;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_ToggleView;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_ToggleLights;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_SonarPing;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_Recover;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_RecenterHead;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_ToggleHud;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_TogglePanel;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_AllStop;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_TogglePilotMode;

	UPROPERTY(Transient)
	TObjectPtr<UInputAction> IA_ToggleEngine;

	// Loaded SFX
	UPROPERTY(Transient)
	TObjectPtr<USoundBase> SplashSound;

	UPROPERTY(Transient)
	TObjectPtr<USoundBase> SonarPingSound;

	UPROPERTY(Transient)
	TObjectPtr<USoundBase> SwitchClickSound;

	UPROPERTY(Transient)
	TObjectPtr<USoundBase> EngineLoopSound;

	UPROPERTY(Transient)
	TWeakObjectPtr<AResearchShip> MotherShip;

	// Optional generated shelf, reset whenever the sub launches.
	UPROPERTY(Transient)
	TArray<TWeakObjectPtr<UStaticMeshComponent>> SeabedComponents;
	// Actual rock geometry, separate from floor-height traces.
	TArray<TWeakObjectPtr<UStaticMeshComponent>> GeologyComponents;
	float TerrainFallbackZ = -11600.0f;

	UPROPERTY(Transient)
	TObjectPtr<UMaterialInstanceDynamic> ShelfMaterial;
	UPROPERTY(Transient)
	TObjectPtr<UMaterialInstanceDynamic> WaterOpticsMaterial;
	UPROPERTY(Transient)
	TObjectPtr<UMaterialParameterCollection> SubmarineWaterMaskMPC;

	// Launch animation state
	bool bLaunching = false;
	bool bSplashPlayed = false;
	float LaunchElapsed = 0.0f;
	float LaunchDuration = 1.15f;
	FVector LaunchStartCm = FVector::ZeroVector;
	FVector LaunchTargetCm = FVector::ZeroVector;

	// Input frame accumulators
	float ForwardInputFrame = 0.0f;
	float YawInputFrame = 0.0f;
	float VerticalInputFrame = 0.0f;
	bool bBoostHeld = false;
	bool bAssistedPiloting = true;
	bool bWasMouseDriving = false;
	bool bAllStopLatched = false;
	float TargetDrivePitchDeg = 0.0f;
	float PendingMouseYawDeg = 0.0f;
	float LastWaterSurfaceZCm = 0.0f;

	// Submarine motion state
	FVector VelocityMS = FVector::ZeroVector;
	float HeadingDeg = 0.0f;
	float CurrentPitchDeg = 0.0f;
	float CurrentRollDeg = 0.0f;
	float CurrentDepthM = 0.0f;
	float CurrentSpeedMS = 0.0f;
	bool bWasUnderwater = false;
	int32 SavedVolumetricFog = INDEX_NONE;

	// First-person cockpit camera & head-look
	void ApplyCockpitView();
	void UpdateMantaProfile(float DeltaTime);
	bool bMantaView = true;
	bool bMantaPanelOpen = false;
	float ProfileCountdown = 0.f;
	TArray<float> MantaProfile;
	bool bPanoramicView = false;
	bool bFloodlightsOn = true;
	bool bEngineRunning = true;
	float EngineSpin = 1.0f;
	bool bShowHud = true;
	float SeatForeAftTrimCm = 0.0f;
	float HeadYawDeg = 0.0f;
	float HeadPitchDeg = -2.0f;
	float TargetHeadYawDeg = 0.0f;
	float TargetHeadPitchDeg = -2.0f;
	float SonarPulseAlpha = 0.0f;
};
