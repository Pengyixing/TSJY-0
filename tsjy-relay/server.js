const WebSocket = require('ws');

const LISTEN_HOST = '::';

function logServerStarted(name, server, port) {
    const address = server.address();
    if (address && typeof address === 'object') {
        console.log(`${name}已启动，监听: [${address.address}]:${address.port}`);
        return;
    }
    console.log(`${name}已启动，端口: ${port}`);
}

// 视频中继服务 (8800)
const wssVideo = new WebSocket.Server({ host: LISTEN_HOST, port: 8800 }, () => {
    logServerStarted('视频中继服务', wssVideo, 8800);
});

let videoProvider = null;
const videoConsumers = new Set();

wssVideo.on('connection', (ws, req) => {
    if (req.url === '/provider') {
        if (videoProvider) {
            console.log('已有视频 Provider，断开旧连接');
            videoProvider.close();
        }
        videoProvider = ws;
        console.log('视频 Provider 已连接');

        ws.on('message', (message, isBinary) => {
            // 广播给所有 Consumer
            for (const consumer of videoConsumers) {
                if (consumer.readyState === WebSocket.OPEN) {
                    consumer.send(message, { binary: isBinary });
                }
            }
        });

        ws.on('close', () => {
            if (videoProvider === ws) {
                videoProvider = null;
                console.log('视频 Provider 已断开');
            }
        });
        ws.on('error', (err) => {
            console.error('视频 Provider 错误:', err);
        });
    } else if (req.url === '/consumer') {
        videoConsumers.add(ws);
        console.log(`视频 Consumer 已连接 (当前总数: ${videoConsumers.size})`);

        ws.on('close', () => {
            videoConsumers.delete(ws);
            console.log(`视频 Consumer 已断开 (当前总数: ${videoConsumers.size})`);
        });
        ws.on('error', (err) => {
            console.error('视频 Consumer 错误:', err);
        });
    } else {
        ws.close();
    }
});

// 控制中继服务 (8801)
const wssControl = new WebSocket.Server({ host: LISTEN_HOST, port: 8801 }, () => {
    logServerStarted('控制中继服务', wssControl, 8801);
});

let controlProvider = null;
const controlConsumers = new Set();

wssControl.on('connection', (ws, req) => {
    if (req.url === '/provider') {
        if (controlProvider) {
            console.log('已有控制 Provider，断开旧连接');
            controlProvider.close();
        }
        controlProvider = ws;
        console.log('控制 Provider 已连接');

        ws.on('message', (message, isBinary) => {
            // 广播给所有 Consumer
            for (const consumer of controlConsumers) {
                if (consumer.readyState === WebSocket.OPEN) {
                    consumer.send(message, { binary: isBinary });
                }
            }
        });

        ws.on('close', () => {
            if (controlProvider === ws) {
                controlProvider = null;
                console.log('控制 Provider 已断开');
            }
        });
        ws.on('error', (err) => {
            console.error('控制 Provider 错误:', err);
        });
    } else if (req.url === '/consumer') {
        controlConsumers.add(ws);
        console.log(`控制 Consumer 已连接 (当前总数: ${controlConsumers.size})`);

        ws.on('message', (message, isBinary) => {
            // 转发给 Provider
            if (controlProvider && controlProvider.readyState === WebSocket.OPEN) {
                controlProvider.send(message, { binary: isBinary });
            }
        });

        ws.on('close', () => {
            controlConsumers.delete(ws);
            console.log(`控制 Consumer 已断开 (当前总数: ${controlConsumers.size})`);
        });
        ws.on('error', (err) => {
            console.error('控制 Consumer 错误:', err);
        });
    } else {
        ws.close();
    }
});
