# Node.js base image from the ECR Public mirror of Docker Hub (avoids Docker Hub rate limits)
FROM public.ecr.aws/docker/library/node:20-alpine

WORKDIR /app

# Install dependencies first so Docker can cache this layer
COPY package*.json ./
RUN npm install --omit=dev

# Copy the app code
COPY . .

# The pipeline passes the Git commit ID as the version
ARG APP_VERSION=v1
ENV APP_VERSION=$APP_VERSION

EXPOSE 3000
CMD ["npm", "start"]
