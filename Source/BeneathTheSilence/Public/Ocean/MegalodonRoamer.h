#pragma once
#include "CoreMinimal.h"
#include "GameFramework/Actor.h"
#include "Ocean/SeabedQuery.h"
#include "Ocean/GeologyQuery.h"
#include "MegalodonRoamer.generated.h"

class USceneComponent;
class USkeletalMesh;
class USkeletalMeshComponent;
class UPoseableMeshComponent;
class UStaticMesh;
class UStaticMeshComponent;
class UAnimSequence;
class UMaterialInstanceDynamic;

/** One peaceful, world-anchored showcase predator. */
UCLASS()
class BENEATHTHESILENCE_API AMegalodonRoamer : public AActor
{
	GENERATED_BODY()
public:
	AMegalodonRoamer();
	virtual void Tick(float DeltaSeconds) override;

	UPROPERTY(EditAnywhere, Category="Megalodon")
	TObjectPtr<USkeletalMesh> SharkMesh;

	UPROPERTY(EditAnywhere, Category="Megalodon")
	TObjectPtr<UStaticMesh> StaticSharkMesh;

	UPROPERTY(EditAnywhere, Category="Megalodon")
	TObjectPtr<UAnimSequence> SwimAnimation;

	UPROPERTY(EditAnywhere, Category="Megalodon", meta=(ClampMin="5", ClampMax="30"))
	float LengthMeters = 18.0f;

	UPROPERTY(EditAnywhere, Category="Megalodon", meta=(ClampMin="0.5", ClampMax="10"))
	float CruiseSpeedMS = 3.2f;

	// Manual correction if imported model faces backwards: set to 180.
	UPROPERTY(EditAnywhere, Category="Megalodon")
	float MeshYawCorrection = 0.0f;

	UPROPERTY(EditAnywhere, Category="Megalodon", meta=(ClampMin="0", ClampMax="20"))
	float TailBendDegrees = 8.0f;

protected:
	virtual void BeginPlay() override;

private:
	UPROPERTY(VisibleAnywhere)
	TObjectPtr<USceneComponent> Root;
	UPROPERTY(VisibleAnywhere)
	TObjectPtr<USkeletalMeshComponent> Animated;
	UPROPERTY(VisibleAnywhere)
	TObjectPtr<UPoseableMeshComponent> Procedural;
	UPROPERTY(VisibleAnywhere)
	TObjectPtr<UStaticMeshComponent> StaticBody;
	UPROPERTY(Transient)
	TObjectPtr<UMaterialInstanceDynamic> SwimMID;

	BeneathSeabed::FTiles CachedFloors;
	BeneathGeology::FSolids CachedRocks;
	TArray<FTransform> Rest;
	TArray<int32> TailBones;
	TArray<FVector> ParentUpAxes;
	FVector RouteCenter = FVector::ZeroVector;
	FVector AvoidOffset = FVector::ZeroVector;
	float RadiusCm = 3400.0f;
	float HalfHeightCmCached = 260.0f;
	float Angle = 0.0f;
	float Clock = 0.0f;
	float MeshYaw = 0.0f;
	float Scale = 1.0f;
	bool bHasRoute = false;
	bool bUseClip = false;
	bool bUseStatic = false;

	bool FindRoute(float HalfHeightCm);
	void ConfigureRig();
	void UpdatePose();
};
