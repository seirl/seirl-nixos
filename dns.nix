{ lib, pkgs, fleet, nixosConfigurations }:

let
  hyjal = fleet.hosts.hyjal;
  managedZones = [ "koin.fr" "epiquote.fr" ];

  # Verify that every nginx virtualHost across the fleet is covered by a managed zone
  # (each zone has @ A/AAAA and single-level * CNAME).
  nginxVhosts = lib.unique (
    lib.concatMap
      (node:
        lib.filter (h: h != "localhost" && lib.hasInfix "." h)
          (lib.attrNames (node.config.services.nginx.virtualHosts or { }))
      )
      (lib.attrValues nixosConfigurations)
  );

  isVhostCovered = vhost:
    lib.any
      (zone:
        vhost == zone
        || (lib.hasSuffix ".${zone}" vhost && !(lib.hasInfix "." (lib.removeSuffix ".${zone}" vhost)))
      )
      managedZones;

  uncoveredVhosts = lib.filter (h: !(isVhostCovered h)) nginxVhosts;

  dnsConfigJs =
    assert lib.assertMsg (uncoveredVhosts == [ ])
      "Nginx virtualHosts not covered by dns.nix: ${lib.concatStringsSep ", " uncoveredVhosts}";
    pkgs.writeText "dnsconfig.js" ''
      var REG_NONE = NewRegistrar("none");
      var DSP_OVH = NewDnsProvider("ovh");

      var HYJAL_IPV4 = "${hyjal.ipv4}";
      var HYJAL_IPV6 = "${hyjal.ipv6}";

      D("koin.fr", REG_NONE, DnsProvider(DSP_OVH),
        A("@", HYJAL_IPV4),
        AAAA("@", HYJAL_IPV6),
        A("hyjal", HYJAL_IPV4),
        AAAA("hyjal", HYJAL_IPV6),
        CNAME("*", "koin.fr."),
        MX("@", 1, "mx4.mail.ovh.net."),
        MX("@", 10, "mx3.mail.ovh.net."),
        TXT("@", "v=spf1 a mx ~all"),
        TXT("_dmarc", "v=DMARC1; p=none;")
      );

      D("epiquote.fr", REG_NONE, DnsProvider(DSP_OVH),
        A("@", HYJAL_IPV4),
        AAAA("@", HYJAL_IPV6),
        CNAME("*", "epiquote.fr."),
        MX("@", 1, "mx4.mail.ovh.net."),
        MX("@", 10, "mx3.mail.ovh.net."),
        TXT("@", "v=spf1 a mx ~all"),
        TXT("_dmarc", "v=DMARC1; p=none;")
      );
    '';

  checkedDnsConfig = pkgs.runCommand "dnsconfig-checked.js"
    { nativeBuildInputs = [ pkgs.dnscontrol ]; }
    ''
      dnscontrol check --config ${dnsConfigJs}
      cp ${dnsConfigJs} $out
    '';

  dns = pkgs.writeShellApplication {
    name = "dns";
    runtimeInputs = [ pkgs.dnscontrol pkgs.sops pkgs.coreutils ];
    text = ''
      cmd="''${1:-}"
      case "$cmd" in
        preview|push|import) shift ;;
        *)
          echo "Usage: dns <preview|push|import> [dnscontrol args...]" >&2
          exit 2
          ;;
      esac

      SECRETS_FILE="''${OVH_DNS_SECRETS_FILE:-secrets/ovh-dns.yaml}"
      if [ ! -f "$SECRETS_FILE" ]; then
        echo "Missing $SECRETS_FILE." >&2
        echo "Create it with: sops $SECRETS_FILE" >&2
        echo "Expected structure:" >&2
        echo "  ovh:" >&2
        echo "    TYPE: OVH" >&2
        echo "    app-key: <application key>" >&2
        echo "    app-secret: <application secret>" >&2
        echo "    consumer-key: <consumer key>" >&2
        echo "(Generate tokens at https://eu.api.ovh.com/createToken/ with GET/POST/PUT/DELETE on /domain/zone/*)" >&2
        exit 1
      fi

      creds="$(mktemp)"
      trap 'rm -f "$creds"' EXIT
      sops -d --output-type json "$SECRETS_FILE" > "$creds"

      case "$cmd" in
        preview) dnscontrol preview --config ${checkedDnsConfig} --creds "$creds" "$@" ;;
        push)    dnscontrol push --config ${checkedDnsConfig} --creds "$creds" "$@" ;;
        import)  dnscontrol get-zones --creds "$creds" --format=js ovh OVH ${lib.concatStringsSep " " managedZones} "$@" ;;
      esac
    '';
  };
in
{
  inherit dnsConfigJs checkedDnsConfig dns;
}
