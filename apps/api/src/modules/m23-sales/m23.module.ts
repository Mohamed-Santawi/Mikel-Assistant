import { Module } from '@nestjs/common';
import { CustomersController } from './customers/customers.controller';
import { CustomersService } from './customers/customers.service';

/** M23 Sales and CRM. Writes only schema m23; other modules are reached through their API or events. */
@Module({ controllers: [CustomersController], providers: [CustomersService], exports: [CustomersService] })
export class M23Module {}
