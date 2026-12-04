export DEVELOPER_DIR ?= /Applications/Xcode.app/Contents/Developer

.PHONY: build app run release clean

build:
	swift build

app:
	scripts/bundle.sh debug

run: app
	open build/VoiceNote.app

release:
	scripts/bundle.sh release

clean:
	rm -rf .build build
