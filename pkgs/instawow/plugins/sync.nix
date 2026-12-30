{ lib, python3, fetchFromGitHub, instawow }:

python3.pkgs.buildPythonPackage rec {
  pname = "instawow-sync";
  version = "0-unstable-2026-12-30";

  src = fetchFromGitHub {
    owner = "seirl";
    repo = "instawow-sync";
    rev = "56b8fa2816691d585c8f50db047c4a4c0c2953f9";
    sha256 = "sha256-L4Xldg6Tdue5TUWESwNyr9cKgZ9AEaRPlnMUpCqNdqo=";
  };

  pythonRemoveDeps = [
    "instawow" # Reverse the dependency
  ];

  pyproject = true;
  build-system = [ python3.pkgs.setuptools ];

  dependencies = with python3.pkgs; [
    click
  ];

  nativeCheckInputs = [
    python3.pkgs.unittestCheckHook
    (python3.pkgs.toPythonModule instawow)
  ];

  meta = with lib; {
    homepage = "https://github.com/seirl/instawow-sync";
    description = "Declarative add-on synchronisation plugin for instawow";
    license = licenses.gpl3;
    maintainers = with maintainers; [ seirl ];
  };
}
