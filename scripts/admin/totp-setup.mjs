// Sets up the second sign-in step. Shows a QR code for the authenticator app, checks a code from the phone, and only
// then prints the value to store as ADMIN_TOTP_SECRET. Nothing is saved or sent anywhere.
// Usage (macOS):  npm run admin:totp-setup
import { randomBytes } from "node:crypto";
import { spawnSync } from "node:child_process";
import { createInterface } from "node:readline/promises";
import { encodeTotpSecret, verifyTotp } from "../../lib/admin/totp.ts";

const secret = encodeTotpSecret(randomBytes(20));
const uri = `otpauth://totp/${encodeURIComponent("VIP Realty:admin")}?secret=${secret}&issuer=${encodeURIComponent("VIP Realty")}`;

// The system's own QR generator, fed over stdin so the key never appears in the process list.
const JXA = `ObjC.import('CoreImage');ObjC.import('AppKit');
function run(){const f=$.CIFilter.filterWithName('CIQRCodeGenerator');
f.setValueForKey($.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile,'inputMessage');f.setValueForKey($('M'),'inputCorrectionLevel');
const r=$.NSBitmapImageRep.alloc.initWithCIImage(f.outputImage);const n=Number(r.pixelsWide);let o='';
for(let y=0;y<n;y++){for(let x=0;x<n;x++)o+=r.colorAtXY(x,y).brightnessComponent<0.5?'1':'0';o+='\\n'}return o}`;
const qr = process.platform === "darwin" ? spawnSync("osascript", ["-l", "JavaScript", "-e", JXA], { input: uri, encoding: "utf8" }) : null;
if (qr?.status === 0) {
  const rows = qr.stdout.trim().split("\n");
  if (rows.length % 2) rows.push("0".repeat(rows[0].length));
  for (let y = 0; y < rows.length; y += 2) {
    // Two modules per character, always black on white so that a phone can read it in a dark terminal.
    const line = [...rows[y]].map((top, x) => ({ "00": " ", "10": "▀", "01": "▄", "11": "█" })[top + rows[y + 1][x]]).join("");
    console.log(`\x1b[30;107m  ${line}  \x1b[0m`);
  }
  console.log("\n1. Authenticator app: + → scan this QR code (every phone that needs access).");
} else {
  console.log("1. Authenticator app: + → enter a setup key (time based).");
}
console.log(`   Or type this key by hand: ${secret.match(/.{4}/g).join(" ")}\n`);

const rl = createInterface({ input: process.stdin, output: process.stdout });
let ok = false;
for (let i = 0; i < 5 && !ok; i++) {
  ok = verifyTotp(secret, await rl.question("2. The 6-digit code the app shows now: ")) !== null;
  if (!ok) console.log("   That code does not match. Try the next one.");
}
rl.close();
if (!ok) {
  console.log("\nNot set up: no code matched. Delete the entry from the app and run this again.");
  process.exit(1);
}
console.log(`\n3. The phone works. Set this in the server environment (Netlify), then redeploy:\n\n   ADMIN_TOTP_SECRET\n   ${secret}\n`);
console.log("   Clear this window afterwards, and never send the value to anyone.");
