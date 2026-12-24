# Prebuilt NInfer-all release (CUDA 12.9, includes sm_86). Nothing is compiled.
# The version and hashes are in release.json, which update.py maintains.
{
  lib,
  stdenv,
  fetchurl,
  zstd,
  zlib,
  makeWrapper,
  addDriverRunpath,
}:
let
  release = lib.importJSON ./release.json;
  inherit (release) version;

  parts = map (
    part:
    fetchurl {
      url = "https://github.com/iamwavecut/ninfer-all/releases/download/${version}/${part.name}";
      inherit (part) sha256;
    }
  ) release.parts;

  libraryPath = lib.makeLibraryPath [
    stdenv.cc.cc.lib
    zlib
    zstd
  ];
in
stdenv.mkDerivation {
  pname = "ninfer-bin";
  inherit version;

  dontUnpack = true;
  dontConfigure = true;
  dontBuild = true;
  # Leave the large CUDA runtime library byte for byte as released.
  dontStrip = true;
  dontPatchELF = true;

  nativeBuildInputs = [
    zstd
    makeWrapper
  ];

  installPhase = ''
    runHook preInstall
    mkdir -p unpacked $out/opt/ninfer $out/bin
    cat ${lib.escapeShellArgs parts} > archive
    tar -xf archive -C unpacked
    cp -a unpacked/ninfer-linux-x64-*/. $out/opt/ninfer/

    # The launchers locate backends/ relative to their own path, so wrap them in place.
    for program in ninfer ninfer-serve ninfer-calibrate; do
      patchelf --set-interpreter ${stdenv.cc.bintools.dynamicLinker} $out/opt/ninfer/$program
      makeWrapper $out/opt/ninfer/$program $out/bin/$program \
        --prefix LD_LIBRARY_PATH : ${libraryPath}:${addDriverRunpath.driverLink}/lib
    done
    runHook postInstall
  '';

  # --help and --version do not load the CUDA runtime, so check its libraries here.
  # Only the NVIDIA driver's libraries may be missing at build time.
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    deps=$(LD_LIBRARY_PATH=${libraryPath} ${stdenv.cc.libc.bin}/bin/ldd \
      $out/opt/ninfer/backends/cuda12/libninfer-runtime.so)
    if echo "$deps" | grep 'not found' | grep -vE 'libcuda\.so|libnvidia'; then
      echo "NInfer runtime has unresolved libraries" >&2
      exit 1
    fi
    $out/bin/ninfer-serve --version
    runHook postInstallCheck
  '';

  meta = {
    description = "CUDA inference engine for selected LLMs (prebuilt)";
    homepage = "https://github.com/iamwavecut/ninfer-all";
    license = lib.licenses.asl20;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "ninfer-serve";
  };
}
