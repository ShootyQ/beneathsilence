#pragma once

#include "CoreMinimal.h"
#include "GameFramework/PlayerController.h"
#include "BeneathPlayerController.generated.h"

class SOceanControlPanel;
class SWidget;

UCLASS()
class BENEATHTHESILENCE_API ABeneathPlayerController : public APlayerController
{
	GENERATED_BODY()

public:
	ABeneathPlayerController();

protected:
	virtual void BeginPlay() override;
	virtual void EndPlay(const EEndPlayReason::Type EndPlayReason) override;

private:
	TSharedPtr<SOceanControlPanel> OceanPanelWidget;
	TSharedPtr<SWidget> OceanPanelViewportContainer;
};
