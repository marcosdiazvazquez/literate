APP := Literate.app
CONTENTS := $(APP)/Contents
EXECUTABLE := $(CONTENTS)/MacOS/Literate
SOURCES := $(wildcard Sources/*.swift)
SWIFTC := swiftc -swift-version 6 -parse-as-library -module-cache-path .build/ModuleCache

.PHONY: build run test
build: $(EXECUTABLE)

.build/Book.icns: Assets/Book.svg Assets/BuildIcon.swift
	mkdir -p .build
	swift -module-cache-path .build/ModuleCache Assets/BuildIcon.swift

$(EXECUTABLE): $(SOURCES) Info.plist Makefile .build/Book.icns
	mkdir -p $(CONTENTS)/MacOS $(CONTENTS)/Resources
	plutil -lint Info.plist
	$(SWIFTC) -O $(SOURCES) -o .build/Literate
	cp Info.plist $(CONTENTS)/
	cp .build/Book.icns $(CONTENTS)/Resources/
	mv .build/Literate $@
	codesign --force --sign - $(APP)
	codesign --verify --strict $(APP)

run: build
	open $(APP)

test: build
	$(SWIFTC) $(filter-out Sources/Literate.swift,$(SOURCES)) Tests/*.swift -o .build/LookupTests
	.build/LookupTests
