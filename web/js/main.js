import { createBridge } from './bridge.js';

const bridge = createBridge(window.location);
const repo = document.getElementById('repo');

try {
  repo.textContent = (await bridge.request('repoInfo', {})).name;
} catch (error) {
  repo.textContent = error.code === 'noRepository' ? 'No repository' : `Error: ${error.message}`;
}
