# Giving a Tind device access to servr.no

Tind works the same with and without this. No tunnel exists until someone runs `tind-enroll`, and nothing about the
server is in the image or in this repository: no address, port, key or network. Access comes from two things outside
Tind: the device's key on the server admin's router, and the enrolment block the admin sends back.

## Enrolling a device

1. On the device: `sudo tind-enroll init`. It makes the device's key pair and prints the **public** key.
2. The user sends the public key to the server admin.
3. The admin adds the key as a WireGuard peer with an address of its own, and sends back an enrolment block.
4. On the device: `sudo tind-enroll apply`, paste the block, press Enter, then Ctrl-D (or `sudo tind-enroll apply FILE`).

`apply` waits up to 12 seconds for the server and says whether it answered. If it did not, the tunnel stays installed and
keeps trying: the key may not be added yet, or the network blocks the VPN.

To change what a device may reach, the admin sends a new block and `apply` is run again. It replaces the old tunnel only
when the new block is valid and the endpoint can be looked up.

## The enrolment block

Example values only:

```
ADDRESS=192.0.2.12/32
SERVER_ENDPOINT=vpn.example.org:51820
SERVER_PUBLIC_KEY=<the server's public key>
ALLOWED_IPS=192.0.2.53/32,198.51.100.10/32
DNS_SERVER=192.0.2.53
```

| Key | What it is |
|---|---|
| `ADDRESS` | The device's own address in the tunnel, always `/32` |
| `SERVER_ENDPOINT` | Name and port the device connects to. A name, so a new public address is picked up by itself |
| `SERVER_PUBLIC_KEY` | The server's key, not the device's (`tind-enroll` refuses the device's own) |
| `ALLOWED_IPS` | What goes through the tunnel. Never everything: this is a split tunnel |
| `DNS_SERVER` | Answers names under `servr.no`. Must be inside `ALLOWED_IPS` |
| `DNS_DOMAIN`, `KEEPALIVE` | Optional; the defaults are in `/etc/tind/servr-tunnel.conf` |

None of the values is secret, but whoever controls `DNS_SERVER` controls what `servr.no` names resolve to while the
tunnel is up. Send the block over a channel you both trust.

**`ALLOWED_IPS` protects nothing.** It only decides what the device sends into the tunnel, and its user can change it.
What a device may reach has to be enforced on the router and the server.

## What the server has to provide

- A WireGuard peer per device, limited to that device's `/32`.
- A DNS server inside the tunnel that answers `*.servr.no` with addresses inside `ALLOWED_IPS`, with two exceptions:
  the endpoint's name gives the public address, and `apt.servr.no` (Tind's updates) gives GitHub's.

If that DNS server stops answering, Tind gives the names back to the network's own DNS after about three minutes, so
updates keep coming, and returns them to the tunnel when it answers again.

## Removing a device

The admin deletes its key on the router. On the device, if it is at hand: `sudo tind-enroll remove --purge-key`.
