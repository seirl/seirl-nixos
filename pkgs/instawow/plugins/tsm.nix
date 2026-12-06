{ lib, python3, fetchFromGitHub, instawow }:

python3.pkgs.buildPythonPackage rec {
  pname = "instawow-tsm";
  version = "0-unstable-2026-12-06";

  src = fetchFromGitHub {
    owner = "seirl";
    repo = "instawow-tsm";
    rev = "08b63b5e9e33440bd16c4176d00fd56274b01fa6";
    sha256 = "sha256-DLCS6cOgUDh/YaKzHi/nKNrlhxzDi39dAZxdgEW13DY=";
  };

  pythonRemoveDeps = [
    "instawow" # Reverse the dependency
  ];

  pyproject = true;
  build-system = [ python3.pkgs.setuptools ];

  dependencies = with python3.pkgs; [
    aiohttp
    click
    loguru
    python-socketio
  ];

  nativeCheckInputs = [
    python3.pkgs.unittestCheckHook
    (python3.pkgs.toPythonModule instawow)
  ];

  meta = with lib; {
    homepage = "https://github.com/seirl/instawow-tsm";
    description = "Instawow plugin for TradeSkillMaster";
    license = licenses.gpl3;
    maintainers = with maintainers; [ seirl ];
  };
}
