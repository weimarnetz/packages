# OWE für den Access Point

Stand: 2026-12-11 · Status: umgesetzt für `vap`, im Test

Erster Test (2026-12-11, MT7981, 25.12): Ein iPhone verbindet sich mit der
offenen SSID und landet automatisch im versteckten OWE-Netz.

## Ziel

Der Access Point eines Knotens (`vap`, „weimarnetz.de | …“) soll verschlüsselt
werden können, ohne dass jemand ein Passwort braucht. OWE (Opportunistic
Wireless Encryption, „Enhanced Open“) verschlüsselt jede Verbindung mit einem
eigenen Schlüssel. Es schützt gegen Mitlesen, aber nicht gegen einen falschen
Access Point mit derselben SSID.

## Entscheidungen

| # | Entscheidung | Begründung |
|---|---|---|
| 1 | Pro Knoten einschaltbar (`ffwizard.settings.owe`), gilt für alle Radios, Default aus | Erst auf einzelnen Knoten Erfahrung sammeln. Nicht pro Radio: Die `vap`-SSID ist auf allen Radios gleich, ob ein Client OWE bekommt, hinge sonst vom Band ab (so im ersten Test passiert) |
| 2 | Nur für `vap`, nur wenn `vap` an ist | `roam` hat auf allen Knoten dieselbe SSID, siehe [Roaming](#roaming) |
| 3 | Transition-Modus | Nutzer sehen eine SSID. Wer OWE kann, wechselt automatisch auf das verschlüsselte Netz |
| 4 | Nur wenn hostapd OWE kann (`hostapd -vowe`) | `wpad-mesh-mbedtls` hat kein OWE. Ohne Unterstützung wird es geloggt und übersprungen |
| 5 | Firewall unverändert | OWE-Clients landen im selben `vap`-Netz |

## Umsetzung

Mit `ffwizard.settings.owe` legt `20_network` auf jedem Radio mit `vap` zwei Interfaces an:

```
config wifi-iface 'wifinet0_vap'          # offen, sichtbar
	option ssid 'weimarnetz.de | 42'
	option network 'vap'
	option ifname 'vap0'
	option owe_transition_ifname 'vapowe0'

config wifi-iface 'wifinet0_vapowe'       # OWE, versteckt
	option ssid 'weimarnetz.de | 42 OWE'
	option network 'vap'
	option encryption 'owe'
	option ieee80211w '2'
	option hidden '1'
	option ifname 'vapowe0'
	option owe_transition_ifname 'vap0'
```

- Die SSID des OWE-Netzes ist die offene SSID plus „ OWE“, auf 32 Bytes gekürzt.
- Feste `ifname`s, weil `owe_transition_ifname` auf den Gerätenamen verweist.
- LuCI zeigt die Option „Access Point verschlüsseln (OWE)“ in den allgemeinen
  Einstellungen, nur wenn hostapd OWE kann.

## Image

Das Image braucht `wpad-mbedtls` statt `wpad-mesh-mbedtls`. Es kann 11s, SAE
und OWE und ist laut den 24.10-Paketlisten nur rund 8 KB größer. `wpad-basic-*`
kann OWE, aber kein 11s.

## Vorbild Berlin

[bbb-configs](https://github.com/freifunk-berlin/bbb-configs)
(`group_vars/all/wireless_profiles.yml`, `roles/cfg_openwrt/templates/common/config/wireless.j2`):

- Standard: zwei sichtbare SSIDs, `berlin.freifunk.net` offen und
  `berlin.freifunk.net Encrypted` mit OWE, ohne Transition.
- 14 Standorte nutzen den Transition-Modus, mit verstecktem OWE-Netz
  `berlin.freifunk.net OWE`.
- Auf 6 GHz gibt es nur OWE, weil offene Netze dort nicht erlaubt sind.

## Roaming

`roam` bleibt vorerst offen. Solange OWE pro Knoten geschaltet wird, gäbe es
dieselbe Roaming-SSID auf Knoten mit und ohne OWE:

- Mit Transition ist unklar, wie sich Clients beim Wechsel zwischen solchen
  Knoten verhalten (siehe [Gluon #2906](https://github.com/freifunk-gluon/gluon/issues/2906)).
- Mit einer zweiten, verschlüsselten Roaming-SSID gäbe es ein Netz, das nur
  dort existiert, wo jemand OWE eingeschaltet hat.

Sinnvoll wird es erst, wenn OWE auf (fast) allen Knoten läuft, dann eher als
Option im Community-Profil.

## Offene Fragen

- Wie verhalten sich unsere Clients (Android, iOS, Windows, macOS, Linux mit
  NetworkManager)? Von einzelnen Clients ist bekannt, dass sie im
  Transition-Modus die offene SSID nicht sehen oder den Namen des versteckten
  Netzes anzeigen.
- Warum nutzt Berlin standardmäßig zwei SSIDs statt Transition?
- Anzahl der Interfaces: Mit 11s, `vap`, OWE und `roam` sind es 4 BSS pro Radio.
  `20_network` prüft bisher nur, ob VAPs überhaupt gehen, nicht, wie viele.
- Airtime: Jedes BSS sendet eigene Beacons, auf 2,4 GHz mit Legacy-Raten spürbar.
