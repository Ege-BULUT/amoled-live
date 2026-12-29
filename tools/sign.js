// Signs dist/index.json, or the SHA256SUMS of a release, with the Ed25519 key in AMOLED_SIGNING_KEY (32 bytes, base64).
import fs from 'node:fs';
import { createPrivateKey, createPublicKey, sign } from 'node:crypto';

const seed = Buffer.from(process.env.AMOLED_SIGNING_KEY ?? '', 'base64');
if (seed.length !== 32) throw new Error('AMOLED_SIGNING_KEY must be 32 bytes in base64');
const der = Buffer.concat([Buffer.from('302e020100300506032b657004220420', 'hex'), seed]);
const key = createPrivateKey({ key: der, format: 'der', type: 'pkcs8' });
const own = createPublicKey(key).export({ format: 'der', type: 'spki' }).subarray(-32).toString('base64');
const trusted = fs.readFileSync(new URL('../player/runtime/trusted.pub', import.meta.url), 'utf8').trim();
if (own !== trusted) throw new Error('this key does not match player/runtime/trusted.pub');
const file = process.argv[2];
fs.writeFileSync(file.replace(/\.json$|$/, '.sig'), sign(null, fs.readFileSync(file), key).toString('base64'));
