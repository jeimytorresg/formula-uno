FROM rust:1 AS build
WORKDIR /app
COPY Cargo.toml Cargo.lock ./
COPY backend ./backend
RUN cargo build --release -p f1-backend

FROM debian:bookworm-slim
RUN useradd --system --no-create-home api
COPY --from=build /app/target/release/f1-backend /usr/local/bin/f1-backend
USER api
EXPOSE 8080
CMD ["f1-backend"]
