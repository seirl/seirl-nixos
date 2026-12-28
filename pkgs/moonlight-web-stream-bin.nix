{ lib, stdenv, fetchurl, autoPatchelfHook, makeWrapper }:

stdenv.mkDerivation rec {
  pname = "moonlight-web-stream-bin";
  version = "3.1.1";

  src = fetchurl {
    # Use the glibc build so localhost resolves via system nsswitch (127.0.0.1) instead of musl's ::1-first order
    url = "https://github.com/MrCreativ3001/moonlight-web-stream/releases/download/v${version}/moonlight-web-x86_64-unknown-linux-gnu.tar.gz";
    sha256 = "06c9a914ff2a0e5ad4dd53c590d388d7113b8c4901e62e7078e43e8741746335";
  };

  nativeBuildInputs = [
    autoPatchelfHook
    makeWrapper
  ];

  buildInputs = [ stdenv.cc.cc.lib ];

  dontBuild = true;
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

    # Flush queued ICE candidates once setAnswer receives the WHEP location; otherwise a >2s launch misses the 2s timer after gathering completes
    substituteInPlace $out/share/moonlight-web-stream/static/stream.js \
      --replace-fail \
        'yield this.peer.setRemoteDescription({type:"answer",sdp:e.answerSdp})})' \
        'yield this.peer.setRemoteDescription({type:"answer",sdp:e.answerSdp}),yield this.sendIceCandidates()})'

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
