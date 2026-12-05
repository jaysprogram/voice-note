export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer

.PHONY: build app run release install test clean

build:
	swift build

app:
	scripts/bundle.sh debug

run: app
	open build/VoiceNote.app

release:
	scripts/bundle.sh release

# Optimized build, copied to /Applications (quit VoiceNote first).
install: release
	rm -rf /Applications/VoiceNote.app
	ditto build/VoiceNote.app /Applications/VoiceNote.app
	@echo "Installed /Applications/VoiceNote.app"

test:
	swift test

clean:
	rm -rf .build build
