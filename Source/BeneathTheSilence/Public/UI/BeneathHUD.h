#pragma once

#include "CoreMinimal.h"
#include "GameFramework/HUD.h"
#include "BeneathHUD.generated.h"

UCLASS()
class BENEATHTHESILENCE_API ABeneathHUD : public AHUD
{
	GENERATED_BODY()

public:
	virtual void DrawHUD() override;
};
