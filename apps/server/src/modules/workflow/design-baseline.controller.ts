import { Body, Controller, Get, Headers, Param, Post, Req, UseGuards } from '@nestjs/common';
import { ApiBearerAuth, ApiHeader, ApiOperation, ApiResponse, ApiTags } from '@nestjs/swagger';
import { ApiErrorResponse } from '../../common/errors/api-error.dto.js';
import { LocalIdentityGuard } from '../platform/platform.controller.js';
import { BaselineCandidateInput, BaselineApprovalInput, DesignCandidateResponse, DesignVersionResponse, DesignBaselineHistory } from './design-baseline.dto.js';
import { DesignBaselineService } from './design-baseline.service.js';

@ApiTags('workflow') @ApiBearerAuth('localBearer') @UseGuards(LocalIdentityGuard)
@ApiResponse({status:400,type:ApiErrorResponse}) @ApiResponse({status:401,type:ApiErrorResponse}) @ApiResponse({status:403,type:ApiErrorResponse}) @ApiResponse({status:404,type:ApiErrorResponse}) @ApiResponse({status:409,type:ApiErrorResponse}) @ApiResponse({status:503,type:ApiErrorResponse})
@Controller('projects/:projectId/design-baselines/:baselineKey')
export class DesignBaselineController {
  constructor(private readonly service:DesignBaselineService){}
  @Get() @ApiOperation({operationId:'getDesignBaselineHistory'}) @ApiResponse({status:200,type:DesignBaselineHistory})
  history(@Req() r:any,@Param('projectId') project:string,@Param('baselineKey') key:string):DesignBaselineHistory {
    return this.service.history(r.localUser,project,key);
  }
  @Post('candidates') @ApiOperation({operationId:'submitDesignBaselineCandidate'}) @ApiResponse({status:201,type:DesignCandidateResponse})
  submit(@Req() r:any,@Param('projectId') project:string,@Param('baselineKey') key:string,@Body() input:BaselineCandidateInput):Promise<DesignCandidateResponse>{
    return this.service.submit(r.localUser,project,key,input);
  }
  @Post('candidates/:candidateId/approval') @ApiHeader({name:'idempotency-key',required:true})
  @ApiOperation({operationId:'approveDesignBaselineCandidate'}) @ApiResponse({status:201,type:DesignVersionResponse})
  approve(@Req() r:any,@Param('projectId') project:string,@Param('baselineKey') key:string,@Param('candidateId') id:string,
    @Body() input:BaselineApprovalInput,@Headers('idempotency-key') requestKey:string):Promise<DesignVersionResponse>{
    return this.service.approve(r.localUser,project,key,id,input,requestKey??'');
  }
}
