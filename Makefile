.PHONY: linux apk deps analyze clean

deps:
	flutter pub get

linux: deps
	flutter build linux --release

apk: deps
	flutter build apk --release

analyze: deps
	flutter analyze

clean:
	flutter clean
