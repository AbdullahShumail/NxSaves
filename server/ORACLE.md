# Run the NxSaves server on a free Oracle Cloud machine

The iPhone app needs a server that is always on, and Oracle gives small machines away for free. You
do steps 1 to 3 in the browser. Step 4 is one command on this PC.

**What you need:** a credit card, or a debit card with a Visa, Mastercard, Discover or American
Express logo that works without a PIN. Prepaid and virtual cards are refused. Oracle uses it to check
who you are, may hold a small amount for a few days, and says it isn't charged unless you upgrade the
account.

## 1. Create the Oracle account

1. Go to <https://signup.oraclecloud.com> and follow the steps.
2. For **Home Region**, pick the one closest to you. It can't be changed later, and your free
   machines can only be created there.
3. Sign in at <https://cloud.oracle.com> once Oracle emails you that the account is ready.

## 2. Create the machine

Open the menu (top left) → **Compute** → **Instances** → **Create instance**.

1. **Name:** `nxsaves`.
2. **Shape:** **Change shape** → **Ampere** → **VM.Standard.A1.Flex**. Set **Number of OCPUs** to 2 and
   **Amount of memory (GB)** to 12 → **Select shape**.
3. **Image:** **Change image** → **Ubuntu** → **Canonical Ubuntu 24.04** → **Select image**.
4. **Networking:** choose **Create new virtual cloud network** and **Create new public subnet**, and
   leave **Automatically assign public IPv4 address** on.
5. **Add SSH keys:** choose **Generate a key pair for me** and click **Save Private Key**. Leave the
   file (`ssh-key-….key`) in Downloads. You can't download it again later.
6. Leave everything else as it is and click **Create**.

When the machine shows **Running**, copy its **Public IP address**.

**"Out of host capacity"?** Oracle has no free Arm machines left in your region right now. Try another
**Availability domain**, or take the small machine: **Change shape** → **Specialty and previous
generation** → **VM.Standard.E2.1.Micro**. It has 1 GB of memory and a fraction of a processor core, so
the server switches to its light mode there: Instagram videos come at about 720p, because converting
the larger ones would take too long.

## 3. Open the ports

1. Menu → **Networking** → **Virtual cloud networks** → click the network you just created.
2. **Security** tab → **Security Lists** → **Default Security List for …** → **Security rules** tab →
   **Add Ingress Rules**.
3. Fill in the first rule: **Source CIDR** `0.0.0.0/0`, **IP Protocol** TCP, **Destination Port Range**
   `80`. Leave **Stateless** off and the source port empty.
4. Click **+ Another Ingress Rule** and enter the same with port `443`.
5. Click **Add Ingress Rules**.

## 4. Install the server

In PowerShell, in the NxSaves folder, with your machine's address:

```powershell
powershell -ExecutionPolicy Bypass -File server\deploy_vm.ps1 -Address 129.151.10.20
```

It finds the key file in Downloads and signs in to the machine. It first checks whether YouTube and
Instagram answer that machine, because they refuse many cloud addresses. Then it installs the rest and
shows the **address** and the **token**. If it stops, the last lines say what to do. Running the same
command again is always safe.

## 5. Connect the iPhone

NxSaves → **Settings** → type the address (with `https://`) and the token → **Connect**.

## If both sites refuse

Give the machine another address and try again:

1. Menu → **Compute** → **Instances** → your machine → **Networking** tab → **Attached VNICs** → click
   the VNIC → **IP administration** tab.
2. Three dots → **Edit** → **No public IP** → **Update**.
3. Three dots → **Edit** → **Ephemeral public IP** → **Update**.
4. Do step 4 again with the new address.

If a few addresses are refused too, run the server at home instead (see the main README). Both sites
answered from this PC's own connection when the setup was tested in December 2026.

If only one site refuses, setup carries on and the other one works. A new address may fix that too.

## Keeping it running

* The server starts again by itself after a crash or a reboot, and updates yt-dlp every night.
* Oracle may stop a free machine that barely does anything for 7 days, and a private server usually
  counts as that. Start it again with **Compute** → **Instances** → your machine → **Start**. It keeps
  its address, so the phone needs no change.
* Oracle may close free accounts that are left idle for 30 days or more, so sign in to its website now
  and then.
* To send a newer version of the server, run the command from step 4 again.
* To see the server's log, with your machine's address:

  ```powershell
  ssh -i "$HOME\.ssh\nxsaves-vm.key" ubuntu@129.151.10.20 "sudo journalctl -u nxsaves -n 50"
  ```

* Settings are in `/etc/nxsaves.env` on the machine. The nightly update runs from
  `/opt/nxsaves/update.sh`.
