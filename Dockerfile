FROM maven:3.9-eclipse-temurin-17 AS build
WORKDIR /workspace
COPY pom.xml .
COPY src ./src
RUN mvn -B -ntp -DskipTests package

FROM eclipse-temurin:17-jre
WORKDIR /app
COPY --from=build /workspace/target/ppayoffline-0.0.1-SNAPSHOT.jar /app/PPayOffline.jar
ENV SPRING_H2_CONSOLE_ENABLED=false
ENV JAVA_TOOL_OPTIONS="-XX:MaxRAMPercentage=55 -XX:ActiveProcessorCount=2"
EXPOSE 8080
USER 10001
ENTRYPOINT ["sh", "-c", "exec java -jar /app/PPayOffline.jar --server.address=0.0.0.0 --server.port=${PORT:-8080}"]
