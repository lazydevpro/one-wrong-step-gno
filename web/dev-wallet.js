// Dev-only: a window.adena stand-in that forwards to scripts/dev-wallet.mjs (local gnodev + test key).
// chain.js loads this only on localhost with ?devwallet=1; real players always use Adena.
const URL_ = 'http://127.0.0.1:5199';
const ok = (data) => ({ status: 'success', data });
let addr = null;

window.adena = {
  async AddEstablish() { return ok({}); },
  async GetNetwork() { return ok({ chainId: 'dev' }); },
  async SwitchNetwork() { return ok({}); },
  async AddNetwork() { return ok({}); },
  async GetAccount() {
    addr ??= (await (await fetch(`${URL_}/account`)).json()).address;
    return ok({ address: addr });
  },
  async DoContract({ messages, gasFee, gasWanted }) {
    const { value } = messages[0];
    const res = await fetch(`${URL_}/call`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ ...value, gasFee, gasWanted }),
    });
    return res.json();
  },
  On() {},
};
