# Xcode is not the active developer directory on every machine; point at it explicitly.
export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer
PROJECT := Tony.xcodeproj
SIMULATOR ?= iPhone 18 Pro
DESTINATION := platform=iOS Simulator,name=$(SIMULATOR)
DERIVED := build/DerivedData
# MemberwiseInit is a macro package; command-line builds run its macros only with this flag.
MACROS := -skipMacroValidation
APP := $(DERIVED)/Build/Products/Debug-iphonesimulator/Tony.app

.PHONY: test test-ui check-imports build run clean

# The test command: the import rule, then the unit tests of TonyLog, TonyCore, TonyStore and TonyPresentation.
test: check-imports
	xcodebuild -project $(PROJECT) -scheme TonyUnitTests \
		-destination '$(DESTINATION)' \
		-derivedDataPath $(DERIVED) $(MACROS) -quiet test

# Each module imports only what its layer allows; TonyApp and TonyWidgets compose and have no rule.
IMPORT := ^[[:space:]]*(@preconcurrency[[:space:]]+)?import[[:space:]]+

TonyLog_IMPORTS           := Foundation Observation Synchronization os
TonyCore_IMPORTS          := Foundation MemberwiseInit Yams Synchronization TonyLog
TonyStore_IMPORTS         := Foundation SwiftData TonyCore TonyLog
TonyAdapters_IMPORTS      := Foundation TonyCore TonyLog EventKit HealthKit UserNotifications FoundationModels BackgroundTasks os
TonyPresentation_IMPORTS  := Foundation MemberwiseInit Observation TonyCore TonyLog TonyUIModels
TonyUIModels_IMPORTS      := Foundation MemberwiseInit
TonyUIKit_IMPORTS         := SwiftUI UIKit CoreText TonyUIModels
TonyScreens_IMPORTS       := SwiftUI Foundation TonyPresentation TonyUIKit TonyUIModels
TonyDebug_IMPORTS         := SwiftUI UIKit TonyPresentation TonyUIKit TonyUIModels TonyLog
CHECKED_MODULES           := TonyLog TonyCore TonyStore TonyAdapters TonyPresentation TonyUIModels TonyUIKit TonyScreens TonyDebug

check-imports:
	@$(foreach module,$(CHECKED_MODULES),$(module)_IMPORTS="$($(module)_IMPORTS)";) \
	status=0; \
	for module in $(CHECKED_MODULES); do \
		allowed=$$(eval echo '$$'$${module}_IMPORTS); \
		for file in $$(grep -rlE --include='*.swift' '$(IMPORT)' $$module); do \
			for imported in $$(grep -E '$(IMPORT)' $$file | sed -E 's/.*import[[:space:]]+(struct |class |enum |protocol |func |var |let |typealias )?([A-Za-z0-9_]+).*/\2/'); do \
				case " $$allowed " in *" $$imported "*) ;; *) echo "error: $$file: $$module must not import $$imported"; status=1;; esac; \
			done; \
		done; \
	done; \
	exit $$status

build:
	xcodebuild -project $(PROJECT) -scheme TonyApp \
		-destination '$(DESTINATION)' \
		-derivedDataPath $(DERIVED) $(MACROS) -quiet build

# Drives the app in the simulator: slower than `make test`, run it when a screen changes.
test-ui:
	xcodebuild -project $(PROJECT) -scheme TonyApp \
		-destination '$(DESTINATION)' \
		-derivedDataPath $(DERIVED) $(MACROS) -quiet test

run: build
	xcrun simctl boot '$(SIMULATOR)' 2>/dev/null || true
	xcrun simctl install '$(SIMULATOR)' $(APP)
	xcrun simctl launch '$(SIMULATOR)' net.matteougolini.tony

clean:
	rm -rf build
