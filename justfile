module_name := "audiomonitor"
lib_name := "libAudioMonitor"

install_dir := env_var_or_default('INSTALL_DIR', env_var('HOME') + '/.hammerspoon/' + module_name)

build_dir := ".build"
arm64_dylib := build_dir + "/arm64-apple-macosx/release/" + lib_name + ".dylib"
x86_64_dylib := build_dir + "/x86_64-apple-macosx/release/" + lib_name + ".dylib"
universal_dylib := build_dir + "/universal/" + lib_name + ".dylib"
lua_source := "Sources/AudioMonitor/Resources/" + module_name + ".lua"

default: build-universal

build-arm64:
    @echo "Building for Apple Silicon (arm64)"
    swift build -c release --arch arm64

build-x86_64:
    @echo "Building for Intel (x86_64)"
    swift build -c release --arch x86_64

alias build := build-universal

[parallel]
build-universal: build-arm64 build-x86_64
    @echo "Creating universal binary"
    @mkdir -p {{build_dir}}/universal
    lipo -create {{arm64_dylib}} {{x86_64_dylib}} -output {{universal_dylib}}

clean:
    @echo "Cleaning build artifacts"
    swift package clean
    rm -rf build dist

install: build-universal
    @echo "Installing to {{install_dir}}"
    @mkdir -p {{install_dir}}
    @cp {{universal_dylib}} {{install_dir}}/internal.so
    @cp {{lua_source}} {{install_dir}}/init.lua
    @cp LICENSE {{install_dir}}/
    @if [ -f "README.md" ]; then cp README.md {{install_dir}}/; fi

uninstall:
    @echo "Uninstalling from {{install_dir}}"
    rm -rf {{install_dir}}

package: build-universal
    @echo "Creating distribution package"
    @mkdir -p dist/{{module_name}}
    @cp {{universal_dylib}} dist/{{module_name}}/internal.so
    @cp {{lua_source}} dist/{{module_name}}/init.lua
    @cp LICENSE dist/{{module_name}}/
    @if [ -f "README.md" ]; then cp README.md dist/{{module_name}}/; fi
    @mkdir -p build
    @cd dist && zip -r {{module_name}}.zip {{module_name}}
