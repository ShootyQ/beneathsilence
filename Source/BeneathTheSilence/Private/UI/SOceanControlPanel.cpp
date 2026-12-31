#include "UI/SOceanControlPanel.h"

#include "GameFramework/PlayerController.h"
#include "Styling/CoreStyle.h"
#include "Submarine/SubmarinePawn.h"
#include "Widgets/Input/SButton.h"
#include "Widgets/Input/SSlider.h"
#include "Widgets/Layout/SBorder.h"
#include "Widgets/Layout/SBox.h"
#include "Widgets/Layout/SScrollBox.h"
#include "Widgets/Layout/SSpacer.h"
#include "Widgets/SBoxPanel.h"
#include "Widgets/SOverlay.h"
#include "Widgets/Text/STextBlock.h"

void SOceanControlPanel::Construct(const FArguments& InArgs)
{
	OwningPC = InArgs._PlayerController;

	const FSlateBrush* WhiteBrush = FCoreStyle::Get().GetBrush("WhiteBrush");

	ChildSlot
	[
		SNew(SOverlay)
		+ SOverlay::Slot()
		.HAlign(HAlign_Right)
		.VAlign(VAlign_Top)
		.Padding(FMargin(0.0f, 20.0f, 20.0f, 20.0f))
		[
			SNew(SBox)
			.WidthOverride(338.0f)
			.Visibility(this, &SOceanControlPanel::GetRootVisibility)
			[
				SNew(SBorder)
				.BorderImage(WhiteBrush)
				.BorderBackgroundColor(FLinearColor(0.02f, 0.05f, 0.09f, 0.78f))
				.Padding(FMargin(12.0f, 10.0f))
				[
					SNew(SVerticalBox)

					// Top Header + Collapse Button
					+ SVerticalBox::Slot()
					.AutoHeight()
					.Padding(0.0f, 0.0f, 0.0f, 6.0f)
					[
						SNew(SHorizontalBox)
						+ SHorizontalBox::Slot()
						.FillWidth(1.0f)
						.VAlign(VAlign_Center)
						[
							SNew(STextBlock)
							.Text(FText::FromString(TEXT("OCEAN & VESSEL CONTROLS")))
							.Font(FCoreStyle::GetDefaultFontStyle("Bold", 11))
							.ColorAndOpacity(FLinearColor(0.45f, 0.86f, 1.0f, 1.0f))
						]
						+ SHorizontalBox::Slot()
						.AutoWidth()
						[
							SNew(SButton)
							.ButtonColorAndOpacity(FLinearColor(0.10f, 0.20f, 0.30f, 0.90f))
							.ContentPadding(FMargin(8.0f, 2.0f))
							.OnClicked_Lambda([this]() -> FReply
							{
								if (ASubmarinePawn* Sub = GetSubmarine(); Sub && Sub->IsMantaView())
								{
									Sub->ToggleMantaPanel();
								}
								else if (AResearchShip* Ship = GetShip())
								{
									Ship->ToggleControlPanel();
								}
								return FReply::Handled();
							})
							[
								SNew(STextBlock)
								.Text_Lambda([this]() -> FText
								{
									if (const ASubmarinePawn* Sub = GetSubmarine(); Sub && Sub->IsMantaView())
										return FText::FromString(TEXT("Hide [Tab]"));
									const AResearchShip* Ship = GetShip();
									return FText::FromString((Ship && Ship->IsControlPanelOpen()) ? TEXT("Hide [Tab]") : TEXT("Open [Tab]"));
								})
								.Font(FCoreStyle::GetDefaultFontStyle("Regular", 9))
								.ColorAndOpacity(FLinearColor(0.86f, 0.94f, 1.0f, 1.0f))
							]
						]
					]

					// Accent Divider
					+ SVerticalBox::Slot()
					.AutoHeight()
					.Padding(0.0f, 0.0f, 0.0f, 8.0f)
					[
						SNew(SBox)
						.HeightOverride(2.0f)
						[
							SNew(SBorder)
							.BorderImage(WhiteBrush)
							.BorderBackgroundColor(FLinearColor(0.18f, 0.68f, 0.86f, 0.85f))
						]
					]

					// Prominent Sub Launch / Recovery Action Button
					+ SVerticalBox::Slot()
					.AutoHeight()
					.Padding(0.0f, 0.0f, 0.0f, 8.0f)
					[
						SNew(SButton)
						.HAlign(HAlign_Center)
						.ContentPadding(FMargin(8.0f, 6.0f))
						.ButtonColorAndOpacity_Lambda([this]() -> FSlateColor
						{
							return GetSubmarine()
								? FSlateColor(FLinearColor(0.76f, 0.38f, 0.14f, 0.96f))
								: FSlateColor(FLinearColor(0.08f, 0.54f, 0.72f, 0.96f));
						})
						.OnClicked_Lambda([this]() -> FReply
						{
							if (ASubmarinePawn* Sub = GetSubmarine())
							{
								Sub->RequestRecoverToShip();
							}
							else if (AResearchShip* Ship = GetShip())
							{
								Ship->LaunchSubmarine();
							}
							return FReply::Handled();
						})
						[
							SNew(STextBlock)
							.Text_Lambda([this]() -> FText
							{
								return GetSubmarine()
									? FText::FromString(TEXT("RECOVER TO R/V SAVVY  [F9]"))
									: FText::FromString(TEXT("LAUNCH COCKPIT 07 SUB  [F9]"));
							})
							.Font(FCoreStyle::GetDefaultFontStyle("Bold", 10))
							.ColorAndOpacity(FLinearColor(0.98f, 0.99f, 1.0f, 1.0f))
						]
					]

					// Collapsible Panel Body (scrollable so controls never clip off smaller PIE viewports)
					+ SVerticalBox::Slot()
					.AutoHeight()
					[
						SNew(SBox)
						.MaxDesiredHeight(560.0f)
						.Visibility(this, &SOceanControlPanel::GetBodyVisibility)
						[
							SNew(SScrollBox)
							+ SScrollBox::Slot()
							[
								SNew(SVerticalBox)

								// === SUBMARINE COCKPIT (shown at top whenever piloting the sub) ===
								+ SVerticalBox::Slot().AutoHeight()
								[
									SNew(SVerticalBox)
									.Visibility_Lambda([this]() -> EVisibility
									{
										return GetSubmarine() ? EVisibility::Visible : EVisibility::Collapsed;
									})
									+ SVerticalBox::Slot().AutoHeight()
									[
										MakeSectionHeader(TEXT("SUBMARINE COCKPIT"))
									]
									+ SVerticalBox::Slot().AutoHeight().Padding(0.0f, 2.0f, 0.0f, 6.0f)
									[
										SNew(SButton)
										.HAlign(HAlign_Center)
										.ContentPadding(FMargin(8.0f, 5.0f))
										.ButtonColorAndOpacity_Lambda([this]() -> FSlateColor
										{
											const ASubmarinePawn* Sub = GetSubmarine();
											const bool bOn = Sub && Sub->IsEngineRunning();
											return bOn
												? FSlateColor(FLinearColor(0.10f, 0.50f, 0.42f, 0.96f))
												: FSlateColor(FLinearColor(0.42f, 0.18f, 0.14f, 0.96f));
										})
										.OnClicked_Lambda([this]() -> FReply
										{
											if (ASubmarinePawn* Sub = GetSubmarine())
											{
												Sub->ToggleEngine();
											}
											return FReply::Handled();
										})
										[
											SNew(STextBlock)
											.Text_Lambda([this]() -> FText
											{
												const ASubmarinePawn* Sub = GetSubmarine();
												return (Sub && Sub->IsEngineRunning())
													? FText::FromString(TEXT("DIESEL MOTOR: RUNNING  —  KILL  [M]"))
													: FText::FromString(TEXT("DIESEL MOTOR: KILLED  —  START  [M]"));
											})
											.Font(FCoreStyle::GetDefaultFontStyle("Bold", 9))
											.ColorAndOpacity(FLinearColor(0.96f, 0.99f, 1.0f, 1.0f))
										]
									]
									+ SVerticalBox::Slot().AutoHeight()
									[
										MakeSliderRow(
											TEXT("Sub Seat Fore / Aft"),
											TAttribute<FText>::CreateLambda([this]()
											{
												const ASubmarinePawn* Sub = GetSubmarine();
												return FText::FromString(Sub ? FString::Printf(TEXT("%+.0f cm"), Sub->GetSeatForeAftOffsetCm()) : TEXT("--"));
											}),
											-45.0f, 45.0f,
											TAttribute<float>::CreateLambda([this]()
											{
												const ASubmarinePawn* Sub = GetSubmarine();
												return Sub ? Sub->GetSeatForeAftOffsetCm() : 0.0f;
											}),
											[this](float V)
											{
												if (ASubmarinePawn* Sub = GetSubmarine()) Sub->SetSeatForeAftOffsetCm(V);
											})
									]
									+ SVerticalBox::Slot().AutoHeight().Padding(0.0f, 0.0f, 0.0f, 6.0f)
									[
										MakeSliderRow(
											TEXT("Shelf Daylight"),
											TAttribute<FText>::CreateLambda([this]()
											{
												const ASubmarinePawn* Sub = GetSubmarine();
												return FText::FromString(Sub ? FString::Printf(TEXT("%.1f"), Sub->GetShelfDaylightStrength()) : TEXT("--"));
											}),
											0.0f, 6.0f,
											TAttribute<float>::CreateLambda([this]()
											{
												const ASubmarinePawn* Sub = GetSubmarine();
												return Sub ? Sub->GetShelfDaylightStrength() : 2.5f;
											}),
											[this](float V)
											{
												if (ASubmarinePawn* Sub = GetSubmarine()) Sub->SetShelfDaylightStrength(V);
											})
									]
								]

								// === SHIP CAMERA ANGLE (shown at top whenever aboard R/V Savvy) ===
								+ SVerticalBox::Slot().AutoHeight()
								[
									SNew(SVerticalBox)
									.Visibility_Lambda([this]() -> EVisibility
									{
										return GetSubmarine() ? EVisibility::Collapsed : EVisibility::Visible;
									})
									+ SVerticalBox::Slot().AutoHeight()
									[
										MakeSectionHeader(TEXT("SHIP CAMERA  [Key V]"))
									]
									+ SVerticalBox::Slot().AutoHeight().Padding(0.0f, 2.0f, 0.0f, 6.0f)
									[
										SNew(SHorizontalBox)
										+ SHorizontalBox::Slot().FillWidth(1.0f).Padding(2.0f)
										[ MakeCameraModeButton(TEXT("Sea-Level"), EShipCameraMode::SeaLevelChase) ]
										+ SHorizontalBox::Slot().FillWidth(1.0f).Padding(2.0f)
										[ MakeCameraModeButton(TEXT("Bridge Deck"), EShipCameraMode::BridgeWing) ]
										+ SHorizontalBox::Slot().FillWidth(1.0f).Padding(2.0f)
										[ MakeCameraModeButton(TEXT("Free Orbit"), EShipCameraMode::FreeOrbit) ]
									]
								]

								// === SEA STATE / WAVE PICKER ===
								+ SVerticalBox::Slot().AutoHeight()
								[
									MakeSectionHeader(TEXT("SEA STATE  [Keys 1 - 6]"))
								]

								+ SVerticalBox::Slot().AutoHeight().Padding(0.0f, 2.0f)
								[
									SNew(SHorizontalBox)
									+ SHorizontalBox::Slot().FillWidth(1.0f).Padding(2.0f)
									[ MakeSeaStateButton(TEXT("1 Calm"), EOceanSeaState::GlassyCalm) ]
									+ SHorizontalBox::Slot().FillWidth(1.0f).Padding(2.0f)
									[ MakeSeaStateButton(TEXT("2 Breeze"), EOceanSeaState::GentleBreeze) ]
									+ SHorizontalBox::Slot().FillWidth(1.0f).Padding(2.0f)
									[ MakeSeaStateButton(TEXT("3 Open"), EOceanSeaState::OpenOcean) ]
								]

								+ SVerticalBox::Slot().AutoHeight().Padding(0.0f, 2.0f, 0.0f, 6.0f)
								[
									SNew(SHorizontalBox)
									+ SHorizontalBox::Slot().FillWidth(1.0f).Padding(2.0f)
									[ MakeSeaStateButton(TEXT("4 Rough"), EOceanSeaState::RoughSeas) ]
									+ SHorizontalBox::Slot().FillWidth(1.0f).Padding(2.0f)
									[ MakeSeaStateButton(TEXT("5 Gale"), EOceanSeaState::AtlanticGale) ]
									+ SHorizontalBox::Slot().FillWidth(1.0f).Padding(2.0f)
									[ MakeSeaStateButton(TEXT("6 Storm"), EOceanSeaState::RogueStorm) ]
								]

								+ SVerticalBox::Slot().AutoHeight()
								[
									MakeSliderRow(
										TEXT("Wave Height Scale"),
										TAttribute<FText>::CreateLambda([this]()
										{
											const AResearchShip* Ship = GetShip();
											if (!Ship) return FText::FromString(TEXT("--"));
											return FText::FromString(FString::Printf(TEXT("%.2fx (~%.1fm)"), Ship->GetWaveHeightScale(), Ship->GetEstimatedWaveHeightMeters()));
										}),
										0.20f, 2.50f,
										TAttribute<float>::CreateLambda([this]()
										{
											const AResearchShip* Ship = GetShip();
											return Ship ? Ship->GetWaveHeightScale() : 1.0f;
										}),
										[this](float V)
										{
											if (AResearchShip* Ship = GetShip()) Ship->SetWaveHeightScale(V);
										})
								]

								+ SVerticalBox::Slot().AutoHeight()
								[
									MakeSliderRow(
										TEXT("Swell / Wind Angle"),
										TAttribute<FText>::CreateLambda([this]()
										{
											const AResearchShip* Ship = GetShip();
											return FText::FromString(Ship ? FString::Printf(TEXT("%03d deg"), FMath::RoundToInt(Ship->GetWindDirectionDeg()) % 360) : TEXT("--"));
										}),
										0.0f, 360.0f,
										TAttribute<float>::CreateLambda([this]()
										{
											const AResearchShip* Ship = GetShip();
											return Ship ? Ship->GetWindDirectionDeg() : 35.0f;
										}),
										[this](float V)
										{
											if (AResearchShip* Ship = GetShip()) Ship->SetWindDirectionDeg(V);
										})
								]

								// === ATMOSPHERE / WEATHER ===
								+ SVerticalBox::Slot().AutoHeight().Padding(0.0f, 8.0f, 0.0f, 0.0f)
								[
									MakeSectionHeader(TEXT("WEATHER & LIGHTING  [Key T]"))
								]

								+ SVerticalBox::Slot().AutoHeight().Padding(0.0f, 2.0f)
								[
									SNew(SHorizontalBox)
									+ SHorizontalBox::Slot().FillWidth(1.0f).Padding(2.0f)
									[ MakeMoodButton(TEXT("Morning"), EOceanMoodPreset::GoldenMorning) ]
									+ SHorizontalBox::Slot().FillWidth(1.0f).Padding(2.0f)
									[ MakeMoodButton(TEXT("Noon"), EOceanMoodPreset::TropicalNoon) ]
									+ SHorizontalBox::Slot().FillWidth(1.0f).Padding(2.0f)
									[ MakeMoodButton(TEXT("Sunset"), EOceanMoodPreset::DramaticSunset) ]
								]

								+ SVerticalBox::Slot().AutoHeight().Padding(0.0f, 2.0f, 0.0f, 6.0f)
								[
									SNew(SHorizontalBox)
									+ SHorizontalBox::Slot().FillWidth(1.0f).Padding(2.0f)
									[ MakeMoodButton(TEXT("Storm Fog"), EOceanMoodPreset::HeavyStormFog) ]
									+ SHorizontalBox::Slot().FillWidth(1.0f).Padding(2.0f)
									[ MakeMoodButton(TEXT("Night"), EOceanMoodPreset::MoonlitNight) ]
								]

								+ SVerticalBox::Slot().AutoHeight()
								[
									MakeSliderRow(
										TEXT("Sea Fog Thickness"),
										TAttribute<FText>::CreateLambda([this]()
										{
											const AResearchShip* Ship = GetShip();
											return FText::FromString(Ship ? FString::Printf(TEXT("%.3f"), Ship->GetFogDensity()) : TEXT("--"));
										}),
										0.0005f, 0.065f,
										TAttribute<float>::CreateLambda([this]()
										{
											const AResearchShip* Ship = GetShip();
											return Ship ? Ship->GetFogDensity() : 0.007f;
										}),
										[this](float V)
										{
											if (AResearchShip* Ship = GetShip()) Ship->SetFogDensity(V);
										})
								]

								+ SVerticalBox::Slot().AutoHeight()
								[
									MakeSliderRow(
										TEXT("Sun Elevation"),
										TAttribute<FText>::CreateLambda([this]()
										{
											const AResearchShip* Ship = GetShip();
											return FText::FromString(Ship ? FString::Printf(TEXT("%.0f deg"), Ship->GetSunElevationDeg()) : TEXT("--"));
										}),
										2.0f, 80.0f,
										TAttribute<float>::CreateLambda([this]()
										{
											const AResearchShip* Ship = GetShip();
											return Ship ? Ship->GetSunElevationDeg() : 22.0f;
										}),
										[this](float V)
										{
											if (AResearchShip* Ship = GetShip()) Ship->SetSunElevationDeg(V);
										})
								]

								// === VESSEL WEIGHT & HYDRODYNAMICS ===
								+ SVerticalBox::Slot().AutoHeight().Padding(0.0f, 8.0f, 0.0f, 0.0f)
								[
									MakeSectionHeader(TEXT("VESSEL PHYSICS & WEIGHT"))
								]

								+ SVerticalBox::Slot().AutoHeight()
								[
									MakeSliderRow(
										TEXT("Displacement Mass"),
										TAttribute<FText>::CreateLambda([this]()
										{
											const AResearchShip* Ship = GetShip();
											return FText::FromString(Ship ? FString::Printf(TEXT("%.0f t"), Ship->GetVesselMassTonnes()) : TEXT("--"));
										}),
										120.0f, 950.0f,
										TAttribute<float>::CreateLambda([this]()
										{
											const AResearchShip* Ship = GetShip();
											return Ship ? Ship->GetVesselMassTonnes() : 380.0f;
										}),
										[this](float V)
										{
											if (AResearchShip* Ship = GetShip()) Ship->SetVesselMassTonnes(V);
										})
								]

								+ SVerticalBox::Slot().AutoHeight()
								[
									MakeSliderRow(
										TEXT("Keel Ballast Stability"),
										TAttribute<FText>::CreateLambda([this]()
										{
											const AResearchShip* Ship = GetShip();
											return FText::FromString(Ship ? FString::Printf(TEXT("%.2fx"), Ship->GetKeelStability()) : TEXT("--"));
										}),
										0.40f, 2.20f,
										TAttribute<float>::CreateLambda([this]()
										{
											const AResearchShip* Ship = GetShip();
											return Ship ? Ship->GetKeelStability() : 1.0f;
										}),
										[this](float V)
										{
											if (AResearchShip* Ship = GetShip()) Ship->SetKeelStability(V);
										})
								]

								+ SVerticalBox::Slot().AutoHeight()
								[
									MakeSliderRow(
										TEXT("Hull Waterline Trim"),
										TAttribute<FText>::CreateLambda([this]()
										{
											const AResearchShip* Ship = GetShip();
											return FText::FromString(Ship ? FString::Printf(TEXT("%+.0f cm"), Ship->GetWaterlineOffsetCm()) : TEXT("--"));
										}),
										-450.0f, 450.0f,
										TAttribute<float>::CreateLambda([this]()
										{
											const AResearchShip* Ship = GetShip();
											return Ship ? Ship->GetWaterlineOffsetCm() : 225.0f;
										}),
										[this](float V)
										{
											if (AResearchShip* Ship = GetShip()) Ship->SetWaterlineOffsetCm(V);
										})
								]
							]
						]
					]
				]
			]
		]
	];
}

ASubmarinePawn* SOceanControlPanel::GetSubmarine() const
{
	if (APlayerController* PC = OwningPC.Get())
	{
		return Cast<ASubmarinePawn>(PC->GetPawn());
	}
	return nullptr;
}

AResearchShip* SOceanControlPanel::GetShip() const
{
	if (APlayerController* PC = OwningPC.Get())
	{
		if (AResearchShip* Ship = Cast<AResearchShip>(PC->GetPawn()))
		{
			return Ship;
		}
		if (ASubmarinePawn* Sub = Cast<ASubmarinePawn>(PC->GetPawn()))
		{
			return Sub->GetMotherShip();
		}
	}
	return nullptr;
}

EVisibility SOceanControlPanel::GetRootVisibility() const
{
	if (const ASubmarinePawn* Sub = GetSubmarine())
	{
		if (Sub->IsMantaView() && !Sub->IsMantaPanelOpen()) return EVisibility::Collapsed;
		return Sub->IsHudVisible() ? EVisibility::SelfHitTestInvisible : EVisibility::Collapsed;
	}
	const AResearchShip* Ship = GetShip();
	return (Ship && Ship->IsHudVisible()) ? EVisibility::SelfHitTestInvisible : EVisibility::Collapsed;
}

EVisibility SOceanControlPanel::GetBodyVisibility() const
{
	if (const ASubmarinePawn* Sub = GetSubmarine(); Sub && Sub->IsMantaView())
		return Sub->IsMantaPanelOpen() ? EVisibility::Visible : EVisibility::Collapsed;
	const AResearchShip* Ship = GetShip();
	return (Ship && Ship->IsControlPanelOpen()) ? EVisibility::Visible : EVisibility::Collapsed;
}

TSharedRef<SWidget> SOceanControlPanel::MakeSectionHeader(const FString& Title)
{
	return SNew(STextBlock)
		.Text(FText::FromString(Title))
		.Font(FCoreStyle::GetDefaultFontStyle("Bold", 9))
		.ColorAndOpacity(FLinearColor(0.70f, 0.84f, 0.92f, 0.95f))
		.Margin(FMargin(0.0f, 2.0f, 0.0f, 4.0f));
}

TSharedRef<SWidget> SOceanControlPanel::MakeCameraModeButton(const FString& Label, EShipCameraMode Mode)
{
	return SNew(SButton)
		.HAlign(HAlign_Center)
		.ContentPadding(FMargin(4.0f, 4.0f))
		.ButtonColorAndOpacity_Lambda([this, Mode]() -> FSlateColor
		{
			const AResearchShip* Ship = GetShip();
			const bool bActive = (Ship && Ship->GetCameraMode() == Mode);
			return bActive
				? FSlateColor(FLinearColor(0.18f, 0.68f, 0.56f, 0.98f))
				: FSlateColor(FLinearColor(0.08f, 0.14f, 0.22f, 0.90f));
		})
		.OnClicked_Lambda([this, Mode]() -> FReply
		{
			if (AResearchShip* Ship = GetShip())
			{
				Ship->SetCameraMode(Mode);
			}
			return FReply::Handled();
		})
		[
			SNew(STextBlock)
			.Text(FText::FromString(Label))
			.Font(FCoreStyle::GetDefaultFontStyle("Regular", 9))
			.ColorAndOpacity(FLinearColor(0.92f, 0.97f, 1.0f, 1.0f))
		];
}

TSharedRef<SWidget> SOceanControlPanel::MakeSeaStateButton(const FString& Label, EOceanSeaState Preset)
{
	return SNew(SButton)
		.HAlign(HAlign_Center)
		.ContentPadding(FMargin(4.0f, 4.0f))
		.ButtonColorAndOpacity_Lambda([this, Preset]() -> FSlateColor
		{
			const AResearchShip* Ship = GetShip();
			const bool bActive = (Ship && Ship->GetSeaState() == Preset);
			return bActive
				? FSlateColor(FLinearColor(0.14f, 0.62f, 0.82f, 0.98f))
				: FSlateColor(FLinearColor(0.08f, 0.14f, 0.22f, 0.90f));
		})
		.OnClicked_Lambda([this, Preset]() -> FReply
		{
			if (AResearchShip* Ship = GetShip())
			{
				Ship->SetSeaState(Preset);
			}
			return FReply::Handled();
		})
		[
			SNew(STextBlock)
			.Text(FText::FromString(Label))
			.Font(FCoreStyle::GetDefaultFontStyle("Regular", 9))
			.ColorAndOpacity(FLinearColor(0.92f, 0.97f, 1.0f, 1.0f))
		];
}

TSharedRef<SWidget> SOceanControlPanel::MakeMoodButton(const FString& Label, EOceanMoodPreset Preset)
{
	return SNew(SButton)
		.HAlign(HAlign_Center)
		.ContentPadding(FMargin(4.0f, 4.0f))
		.ButtonColorAndOpacity_Lambda([this, Preset]() -> FSlateColor
		{
			const AResearchShip* Ship = GetShip();
			const bool bActive = (Ship && Ship->GetOceanMood() == Preset);
			return bActive
				? FSlateColor(FLinearColor(0.78f, 0.54f, 0.18f, 0.98f))
				: FSlateColor(FLinearColor(0.08f, 0.14f, 0.22f, 0.90f));
		})
		.OnClicked_Lambda([this, Preset]() -> FReply
		{
			if (AResearchShip* Ship = GetShip())
			{
				Ship->ApplyOceanMood(Preset);
			}
			return FReply::Handled();
		})
		[
			SNew(STextBlock)
			.Text(FText::FromString(Label))
			.Font(FCoreStyle::GetDefaultFontStyle("Regular", 9))
			.ColorAndOpacity(FLinearColor(0.94f, 0.97f, 1.0f, 1.0f))
		];
}

TSharedRef<SWidget> SOceanControlPanel::MakeSliderRow(
	const FString& Label,
	TAttribute<FText> ValueText,
	float MinVal,
	float MaxVal,
	TAttribute<float> ValueAttr,
	TFunction<void(float)> OnChanged)
{
	return SNew(SVerticalBox)
		+ SVerticalBox::Slot()
		.AutoHeight()
		.Padding(0.0f, 3.0f, 0.0f, 1.0f)
		[
			SNew(SHorizontalBox)
			+ SHorizontalBox::Slot().FillWidth(1.0f)
			[
				SNew(STextBlock)
				.Text(FText::FromString(Label))
				.Font(FCoreStyle::GetDefaultFontStyle("Regular", 9))
				.ColorAndOpacity(FLinearColor(0.78f, 0.88f, 0.94f, 0.95f))
			]
			+ SHorizontalBox::Slot().AutoWidth()
			[
				SNew(STextBlock)
				.Text(ValueText)
				.Font(FCoreStyle::GetDefaultFontStyle("Bold", 9))
				.ColorAndOpacity(FLinearColor(0.95f, 0.88f, 0.58f, 1.0f))
			]
		]
		+ SVerticalBox::Slot()
		.AutoHeight()
		.Padding(0.0f, 0.0f, 0.0f, 4.0f)
		[
			SNew(SSlider)
			.MinValue(MinVal)
			.MaxValue(MaxVal)
			.Value(ValueAttr)
			.SliderBarColor(FLinearColor(0.16f, 0.30f, 0.42f, 1.0f))
			.SliderHandleColor(FLinearColor(0.32f, 0.82f, 1.0f, 1.0f))
			.OnValueChanged_Lambda([OnChanged](float NewValue)
			{
				OnChanged(NewValue);
			})
		];
}
