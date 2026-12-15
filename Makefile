# Lento: build commands. Public identity lives in Config/app.env; personal signing and
# notarization settings in Config/app.local.env (untracked, see Config/app.local.env.example).
include Config/app.env
-include Config/app.local.env
export

.PHONY: build run dev test release publish appstore clean icon

build:            ## Debug build → build/debug/$(APP_NAME).app
	scripts/bundle.sh debug

run: build        ## Build and launch the debug app
	open "build/debug/$(APP_NAME).app"

dev:              ## Rebuild and relaunch the debug app whenever a source file changes
	scripts/dev.sh

test:             ## Unit tests
	swift test

release:          ## (VERSION comes from Config/app.env; BUILD goes up by one) Universal build, Developer ID sign, DMG, notarize, staple, verify
	RELEASE_VERSION=$(VERSION) scripts/release.sh

publish:          ## Tag v$(VERSION), push the tag, GitHub release with the DMG and appcast.xml (after make release)
	scripts/publish.sh

appstore:         ## Mac App Store .pkg (Apple Distribution, sandboxed); UPLOAD=1 also uploads
	UPLOAD=$(UPLOAD) scripts/appstore.sh

icon:             ## Regenerate the placeholder icon
	rm -rf build/AppIcon.iconset build/AppIcon.icns

clean:
	rm -rf build dist .build
