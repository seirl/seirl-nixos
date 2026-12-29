{
  network = {
    domain = "seirl.local";
    wireguard = {
      server = "hyjal";
      port = 51820;
      subnet4 = "10.100.0";
      subnet6 = "fdd2:cdae:f4b4:ad0d";
      mask4 = 24;
      mask6 = 64;
    };
  };

  dns = {
    zones = [ "koin.fr" "epiquote.fr" ];
  };

  probes = import ./probes.nix;

  hosts = {
    hyjal = rec {
      publicHost = "hyjal.koin.fr";
      ipv4 = "95.216.87.10";
      ipv6 = "2a01:4f9:2b:c90:a000::1";
      wireguard = {
        id = 1;
        externalIp = ipv4;
        publicKey = "BmectuKYQgE0CHyfU8OlKyxfwXSds6JustGUEJCnYUs=";
      };
      monitored = true;
    };

    dalaran = {
      wireguard = {
        id = 2;
        publicKey = "DTAFYlb1QnIbEl22j3PiA2JBnwLunqiyR9jJ4R3Bmzw=";
      };
      monitored = true;
    };

    redridge = {
      wireguard = {
        id = 3;
        publicKey = "WjYll9aqjlQGc9x1Pqs0ieLjBA6fc4+jWDQIzo3qdzE=";
      };
      monitored = true;
    };

    buzzard = {
      # legacy armv6l node
    };

    corplaptop = {
      wireguard = {
        id = 4;
        publicKey = "ZdOiH8yr7BgxNumDplU6/Yn+uqQzSnSolAfqn/NG1mo=";
      };
    };
  };
}
