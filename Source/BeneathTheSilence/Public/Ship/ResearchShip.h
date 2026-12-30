#pragma once

#include "CoreMinimal.h"
#include "GameFramework/Pawn.h"
#include "InputActionValue.h"
#include "ResearchShip.generated.h"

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
 * R/V Savvy — Drivable 36m oceanographic research vessel with 6-point damped
 * hydrodynamic buoyancy, smooth 360-degree orbit camera, throttle-reactive
 * diesel acoustics, maritime night lighting, and live lighting mood cycling.
 */
UCLASS(Blueprintable)
class BENEATHTHESILENCE_API AResearchShip : public APawn
{
	GENERATED_BODY()

public:
	AResearchShip();

	virtual void Tick(float DeltaTime) override;
	virtual void SetupPlayerInputComponent(UInputComponent* PlayerInputComponent) override;

	UFUNCTION(BlueprintCallable, Category = "Ship|Audio")
	void SetDieselLoopSound(USoundBase* NewSound);

	UFUNCTION(BlueprintCallable, Category = "Ship|Mesh")
	void SetShipStaticMesh(UStaticMesh* NewMesh);

	UFUNCTION(BlueprintCallable, Category = "Ship|Atmosphere")
	void CycleOceanMood();

	UFUNCTION(BlueprintCallable, Category = "Ship|Atmosphere")
	void ApplyOceanMood(EOceanMoodPreset Preset);

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	float GetSpeedKnots() const { return ForwardSpeedCmS * 0.01f * 1.94384f; }

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	float GetHeadingDegrees() const;

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	float GetThrottleNormalized() const { return Throttle; }

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	float GetWaveElevationMeters() const { return CurrentHeaveCm * 0.01f; }

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	bool IsUsingWaterPlugin() const { return bLastSampleFromWaterPlugin; }

	UFUNCTION(BlueprintPure, Category = "Ship|Telemetry")
	FString GetOceanMoodName() const;

	UFUNCTION(BlueprintPure, Category = "Ship|HUD")
	bool IsHudVisible() const { return bShowHud; }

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

	// --- Hull Alignment & Buoyancy ---

	/** Raises or lowers the imported ship mesh relative to mean sea level (cm). */
	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Hull", meta = (ClampMin = "-600.0", ClampMax = "600.0"))
	float WaterlineOffsetCm = 265.0f;

	/** Rotates the imported ship mesh around Z so the bow aligns with Actor +X forward. */
	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Hull")
	float MeshYawOffsetDeg = 180.0f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Buoyancy")
	float HeaveStiffness = 3.2f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Buoyancy")
	float HeaveDamping = 2.4f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Buoyancy")
	float PitchStiffness = 2.8f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Buoyancy")
	float PitchDamping = 2.5f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Buoyancy")
	float RollStiffness = 2.4f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Buoyancy")
	float RollDamping = 2.0f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Buoyancy")
	float MaxPitchDeg = 15.0f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Buoyancy")
	float MaxRollDeg = 17.0f;

	/** Fallback swell intensity when no WaterBodyOcean is active yet. */
	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Buoyancy")
	float FallbackSwellScale = 1.0f;

	// --- Propulsion & Helm ---

	/** Maximum ahead speed in cm/s (820 cm/s = ~16 knots). */
	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Propulsion")
	float MaxAheadSpeedCmS = 820.0f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Propulsion")
	float MaxAsternSpeedCmS = 320.0f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Propulsion")
	float ThrottleRate = 0.55f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Propulsion")
	float AccelResponse = 0.75f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Propulsion")
	float MaxTurnRateDegS = 24.0f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Propulsion")
	float RudderResponse = 2.2f;

	// --- Camera ---

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Camera")
	float MinCameraDistanceCm = 1800.0f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Camera")
	float MaxCameraDistanceCm = 11500.0f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Camera")
	float CameraOrbitSensitivity = 1.8f;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Camera")
	float CameraZoomStepCm = 450.0f;

	// --- Audio ---

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Audio")
	TObjectPtr<USoundBase> DieselLoopSound;

	UPROPERTY(EditAnywhere, BlueprintReadWrite, Category = "Ship|Atmosphere")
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

	void UpdateNavigation(float DeltaTime);
	void UpdateBuoyancy(float DeltaTime);
	void UpdateDieselAudio(float DeltaTime);
	void SetMaritimeLightsFactor(float Factor);
	float SampleStationHeight(const FVector& CenterXY, const FQuat& YawQuat, const FVector& LocalStationCm, bool& bOutWaterPlugin);

	// Runtime Enhanced Input assets (zero Blueprint asset setup required)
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

	// Live ship state
	float ThrottleInputFrame = 0.0f;
	float SteerInputFrame = 0.0f;
	float Throttle = 0.0f;
	float Rudder = 0.0f;
	float ForwardSpeedCmS = 0.0f;
	float HeadingDeg = 0.0f;

	// Damped buoyancy spring state
	float CurrentHeaveCm = 0.0f;
	float HeaveVelCmS = 0.0f;
	float CurrentPitchDeg = 0.0f;
	float PitchVelDegS = 0.0f;
	float CurrentRollDeg = 0.0f;
	float RollVelDegS = 0.0f;
	bool bLastSampleFromWaterPlugin = false;

	// Orbit camera target state
	float OrbitYawDeg = -145.0f;
	float OrbitPitchDeg = -16.0f;
	float TargetArmLengthCm = 4600.0f;

	bool bShowHud = true;
};
