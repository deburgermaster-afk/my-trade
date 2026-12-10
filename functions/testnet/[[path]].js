import { proxy } from '../_proxy.js';
export const onRequest = ({ request, params }) => proxy('testnet', request, params);
