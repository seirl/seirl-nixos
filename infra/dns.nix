{ lib, pkgs, fleet }:

let
  hyjal = fleet.hosts.hyjal;
  managedZones = fleet.dns.zones;

  dnsConfigJs = pkgs.writeText "dnsconfig.js" ''
    var REG_NONE = NewRegistrar("none");
    var DSP_OVH = NewDnsProvider("ovh");

    var HYJAL_IPV4 = "${hyjal.ipv4}";
    var HYJAL_IPV6 = "${hyjal.ipv6}";

    D("koin.fr", REG_NONE, DnsProvider(DSP_OVH, 0),
      DefaultTTL(3600),
      IGNORE("@", "NS"),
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

    D("epiquote.fr", REG_NONE, DnsProvider(DSP_OVH, 0),
      DefaultTTL(3600),
      IGNORE("@", "NS"),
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
    runtimeInputs = [ pkgs.dnscontrol pkgs.sops ];
    text = ''
      creds="!sops -d --output-type json $(printf %q "''${OVH_DNS_SECRETS_FILE:-${../secrets/ovh-dns.yaml}}")"

      case "''${1:-}" in
        preview) shift; dnscontrol preview --config ${checkedDnsConfig} --creds "$creds" "$@" ;;
        push)    shift; dnscontrol push --config ${checkedDnsConfig} --creds "$creds" "$@" ;;
        import)  shift; dnscontrol get-zones --creds "$creds" --format=js ovh ${lib.concatStringsSep " " managedZones} "$@" ;;
        *) echo "Usage: dns <preview|push|import> [dnscontrol args...]" >&2; exit 2 ;;
      esac
    '';
  };
in
{
  inherit dnsConfigJs checkedDnsConfig dns;
}
