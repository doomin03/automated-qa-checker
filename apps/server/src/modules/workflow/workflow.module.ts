import { Module } from '@nestjs/common';
import { PlatformModule } from '../platform/platform.module.js';
import { WorkflowController } from './workflow.controller.js';
import { WorkflowRepository } from './workflow.repository.js';
import { WorkflowService } from './workflow.service.js';
import { DesignBaselineService } from './design-baseline.service.js';
import { DesignBaselineController } from './design-baseline.controller.js';
@Module({imports:[PlatformModule],controllers:[WorkflowController,DesignBaselineController],providers:[WorkflowRepository,WorkflowService,DesignBaselineService],exports:[WorkflowService,DesignBaselineService]})
export class WorkflowModule {}
