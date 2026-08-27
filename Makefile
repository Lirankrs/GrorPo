PROJECT := GrorPo.xcodeproj
SCHEME := GrorPo
DERIVED_DATA := work/DerivedData
DESTINATION := platform=macOS,arch=arm64

.PHONY: build test clean open package

build:
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -destination '$(DESTINATION)' -derivedDataPath $(DERIVED_DATA) build

test:
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -configuration Debug -destination '$(DESTINATION)' -derivedDataPath $(DERIVED_DATA) test

open: build
	open $(DERIVED_DATA)/Build/Products/Debug/GrorPo.app

package:
	./scripts/package_release.sh

clean:
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -derivedDataPath $(DERIVED_DATA) clean
