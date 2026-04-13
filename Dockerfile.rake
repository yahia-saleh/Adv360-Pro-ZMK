FROM ruby:3.3-alpine
RUN apk add --no-cache make
WORKDIR /app
CMD ["rake", "dtsi"]
