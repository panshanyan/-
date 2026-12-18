const { contextBridge, ipcRenderer } = require('electron');
contextBridge.exposeInMainWorld('__desktop', true);
// 自動更新的狀態與操作（介面同 Android 的 window.RCNative）
contextBridge.exposeInMainWorld('RCNative', {
  status: () => ipcRenderer.sendSync('upd', 'status'),
  startUpdate: () => ipcRenderer.send('upd', 'start'),
  apply: () => ipcRenderer.send('upd', 'apply'),
  installShell: () => ipcRenderer.send('upd', 'shell'),
  legacy: () => '',
});
