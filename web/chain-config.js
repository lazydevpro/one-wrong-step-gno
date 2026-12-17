// Networks the frontend can play on. Pick one with ?net=mainnet|onyx|local (default: mainnet).
// For a local gnodev realm loaded from its own folder, pass ?net=local&realm=gno.land/r/ows/onewrongstep.
const DEPLOYER = 'g1n3q3etn2n6pnj0vwghpsdszxf8lsq9pc43ag4l';
const REALM = `gno.land/r/${DEPLOYER}/onewrongstep`;

export const NETWORKS = {
  onyx: {
    label: 'ONYX TESTNET',
    chainId: 'onyx-1',
    chainName: 'Gno.land Onyx',
    // The official rpc.onyx.testnets.gno.land drops most requests; Onbloc's (Adena's own) node is reliable.
    rpc: 'https://onyx.rpc.onbloc.xyz',
    gnoweb: 'https://onyx.testnets.gno.land',
    realm: REALM,
    faucet: 'https://faucet.gno.land',
  },
  mainnet: {
    label: 'GNO.LAND',
    chainId: 'gnoland-1',
    chainName: 'Gno.land',
    rpc: 'https://rpc.gno.land',
    gnoweb: 'https://gno.land',
    realm: REALM,
    faucet: null,
  },
  local: {
    label: 'LOCAL GNODEV',
    chainId: 'dev',
    chainName: 'gnodev',
    rpc: 'http://127.0.0.1:26657',
    gnoweb: 'http://127.0.0.1:8888',
    realm: 'gno.land/r/ows/onewrongstep',
    faucet: null,
  },
};

const q = new URLSearchParams(typeof location !== 'undefined' ? location.search : '');
const net = NETWORKS[q.get('net')] ? q.get('net') : 'mainnet';
export const CHAIN = { net, ...NETWORKS[net], ...(q.get('realm') ? { realm: q.get('realm') } : {}) };
