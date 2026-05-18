FROM node:18-alpine

WORKDIR /app

# 仅拷贝依赖清单，利用缓存加速构建
COPY package*.json ./
RUN npm install --production

# 拷贝源代码
COPY server.js ./

# 暴露视频与控制 WebSocket 端口
EXPOSE 8800
EXPOSE 8801

# 启动服务
CMD ["node", "server.js"]
