#pragma once

#include "CoreMinimal.h"
#include "GameFramework/HUD.h"
#include "BeneathHUD.generated.h"

class ASubmarinePawn;
class UTexture2D;

UCLASS()
class BENEATHTHESILENCE_API ABeneathHUD : public AHUD
{
	GENERATED_BODY()

public:
	virtual void DrawHUD() override;

private:
	void DrawManta(const ASubmarinePawn* Sub);
	UPROPERTY(Transient)
	TObjectPtr<UTexture2D> MantaTexture;
	void DrawCanopyReflections(const ASubmarinePawn* Sub, float W, float H, float Base);
	UPROPERTY(Transient)
	TObjectPtr<UTexture2D> CanopyTexture;
	bool bMantaLoadAttempted = false;
};
