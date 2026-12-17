# Stage 1: Build frontend static bundle
FROM node:22-alpine AS frontend-build
WORKDIR /src/frontend
COPY frontend/package*.json ./
RUN npm ci
COPY frontend/ ./
RUN npm run build

# Stage 2: Build .NET 10 API
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS backend-build
WORKDIR /src
COPY backend/Delta.Api/Delta.Api.csproj backend/Delta.Api/
RUN dotnet restore backend/Delta.Api/Delta.Api.csproj
COPY backend/ backend/
COPY --from=frontend-build /src/backend/Delta.Api/wwwroot backend/Delta.Api/wwwroot
RUN dotnet publish backend/Delta.Api/Delta.Api.csproj -c Release -o /app/publish --no-restore

# Stage 3: Runtime
FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS runtime
WORKDIR /app
ENV ASPNETCORE_URLS=http://0.0.0.0:5080
ENV DELTA_DATA_DIR=/app/data
ENV TZ=Asia/Shanghai
EXPOSE 5080
VOLUME ["/app/data"]
COPY --from=backend-build /app/publish ./
ENTRYPOINT ["dotnet", "Delta.Api.dll"]
