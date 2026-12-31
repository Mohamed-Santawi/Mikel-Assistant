import 'reflect-metadata';
import { NestFactory } from '@nestjs/core';
import { FastifyAdapter, type NestFastifyApplication } from '@nestjs/platform-fastify';
import helmet from '@fastify/helmet';
import multipart from '@fastify/multipart';
import { AppModule } from './app.module';
import { env } from './platform/config/env';

async function bootstrap() {
  const app = await NestFactory.create<NestFastifyApplication>(
    AppModule,
    new FastifyAdapter({ logger: true, genReqId: () => crypto.randomUUID() }),
  );
  await app.register(helmet);
  await app.register(multipart); // documents (M30); size limits are set per request
  app.enableShutdownHooks();
  await app.listen(env.PORT, '0.0.0.0');
  // one service instead of two on small hosting plans (Render free tier): the outbox relay runs in this process
  if (process.env.RELAY_IN_API === 'true') (await import('./worker/relay')).startRelay();
}
void bootstrap();
