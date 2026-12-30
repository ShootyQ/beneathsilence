#pragma once

#include "CoreMinimal.h"
#include "Ocean/OceanWaveSampler.h"
#include "Ship/ResearchShip.h"
#include "Widgets/SCompoundWidget.h"

class APlayerController;

/**
 * Sleek translucent maritime Slate overlay allowing live control of UE 5.9's
 * WaterBodyOcean sea state, wave height scale, wind angle, weather/fog/sun,
 * and R/V Savvy's physical displacement mass, keel ballast, and draft.
 */
class BENEATHTHESILENCE_API SOceanControlPanel : public SCompoundWidget
{
public:
	SLATE_BEGIN_ARGS(SOceanControlPanel) {}
		SLATE_ARGUMENT(TWeakObjectPtr<APlayerController>, PlayerController)
	SLATE_END_ARGS()

	void Construct(const FArguments& InArgs);

private:
	AResearchShip* GetShip() const;
	EVisibility GetRootVisibility() const;
	EVisibility GetBodyVisibility() const;

	TSharedRef<SWidget> MakeSectionHeader(const FString& Title);
	TSharedRef<SWidget> MakeSeaStateButton(const FString& Label, EOceanSeaState Preset);
	TSharedRef<SWidget> MakeMoodButton(const FString& Label, EOceanMoodPreset Preset);
	TSharedRef<SWidget> MakeSliderRow(
		const FString& Label,
		TAttribute<FText> ValueText,
		float MinVal,
		float MaxVal,
		TAttribute<float> ValueAttr,
		TFunction<void(float)> OnChanged);

	TWeakObjectPtr<APlayerController> OwningPC;
};
