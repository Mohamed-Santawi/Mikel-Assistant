import { Module } from '@nestjs/common';
import { M31Controller } from './m31.controller';
import { ApprovalsController } from './approvals.controller';
import { QueuesService } from './queues.service';
import { TasksService } from './tasks.service';
import { ApprovalsService } from './approvals.service';
import { EscalationService } from './escalation.service';

/**
 * M31 Workflow: queues, tasks and assignment, approvals with delegation, escalation of overdue tasks.
 * Other modules create tasks through TasksService and approvals through ApprovalsService.
 */
@Module({
  controllers: [M31Controller, ApprovalsController],
  providers: [QueuesService, TasksService, ApprovalsService, EscalationService],
  exports: [QueuesService, TasksService, ApprovalsService],
})
export class M31Module {}
