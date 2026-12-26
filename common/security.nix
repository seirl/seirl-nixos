{ config, lib, fleet, ... }:

let
  acmeDomains = lib.unique (
    lib.concatMap (c: [ c.domain ] ++ c.extraDomainNames)
      (lib.attrValues config.security.acme.certs)
  );
  isCoveredByDns = domain:
    lib.any
      (zone:
        domain == zone
        || (lib.hasSuffix ".${zone}" domain && !(lib.hasInfix "." (lib.removeSuffix ".${zone}" domain)))
      )
      fleet.dns.zones;
  uncoveredDomains = lib.filter (d: !(isCoveredByDns d)) acmeDomains;
in
{
  security.acme.acceptTerms = true;
  security.acme.defaults.email = "antoine.pietri1+acme@gmail.com";

  assertions = [
    {
      assertion = uncoveredDomains == [ ];
      message = "ACME domains not covered by fleet.dns.zones: ${lib.concatStringsSep ", " uncoveredDomains}";
    }
  ];
}
