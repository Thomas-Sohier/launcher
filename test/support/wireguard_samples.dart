/// 32 bytes of nothing: the shape of a WireGuard key, not a key in use.
const sampleKey = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=';

const wireGuardSample =
    '''
# From the VPN
[Interface]
PrivateKey = $sampleKey
Address = 10.0.0.2/32, fd00::2/128
DNS = 10.0.0.1

[Peer]
PublicKey = $sampleKey
AllowedIPs = 0.0.0.0/0, ::/0
Endpoint = vpn.example.com:51820
PersistentKeepalive = 25''';
