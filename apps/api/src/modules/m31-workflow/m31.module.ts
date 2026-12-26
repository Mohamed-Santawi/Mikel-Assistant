import { Module } from '@nestjs/common';
import { M31Controller } from './m31.controller';
import { QueuesService } from './queues.service';
import { TasksService } from './tasks.service';

/** M31 Workflow: queues, tasks and assignment. Other modules create tasks through TasksService. */
@Module({
  controllers: [M31Controller],
  providers: [QueuesService, TasksService],
  exports: [QueuesService, TasksService],
})
export class M31Module {}
