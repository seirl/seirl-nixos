{ lib, stdenv, fetchurl, makeWrapper }:

stdenv.mkDerivation rec {
  pname = "moonlight-web-stream-bin";
  version = "3.0.2";

  src = fetchurl {
    url = "https://github.com/MrCreativ3001/moonlight-web-stream/releases/download/v${version}/moonlight-web-x86_64-unknown-linux-musl.tar.gz";
    sha256 = "7197fdc842c79445453a7ceff95d41a41046356477a17e81b038e3a1e9c1d0b8";
  };

  nativeBuildInputs = [ makeWrapper ];

  dontBuild = true;
  dontPatchELF = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall

    mkdir -p $out/bin $out/libexec/moonlight-web-stream $out/share/moonlight-web-stream
    install -m 755 web-server $out/libexec/moonlight-web-stream/web-server
    cp -r static $out/share/moonlight-web-stream/static

    # Work around broken H.264 4:4:4 chroma decode with Moonshine + Chrome WebRTC
    substituteInPlace $out/share/moonlight-web-stream/static/stream.js \
      --replace-fail 'h264High8444:!0' 'h264High8444:!1' \
      --replace-fail 'h264High8444=!0' 'h264High8444=!1'

    makeWrapper $out/libexec/moonlight-web-stream/web-server $out/bin/moonlight-web-stream \
      --chdir $out/share/moonlight-web-stream

    runHook postInstall
  '';

  meta = {
    description = "WebRTC-based Moonlight web streaming server";
    homepage = "https://github.com/MrCreativ3001/moonlight-web-stream";
    mainProgram = "moonlight-web-stream";
    platforms = [ "x86_64-linux" ];
  };
}
