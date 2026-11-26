import { ApiProperty } from '@nestjs/swagger';
import { IsInt, IsString, Matches, MaxLength, Min } from 'class-validator';

export class BaselineCandidateInput {
  @ApiProperty() @IsString() @Matches(/^[A-Za-z0-9_-]{1,128}$/) runId!: string;
  @ApiProperty() @IsString() @Matches(/^[A-Za-z0-9_-]{1,128}$/) reportArtifactId!: string;
}
export class BaselineApprovalInput {
  @ApiProperty({ minimum: 0 }) @IsInt() @Min(0) expectedRevision!: number;
  @ApiProperty() @IsString() @Matches(/\S/) @MaxLength(1024) reason!: string;
}
export class DesignCandidateResponse {
  @ApiProperty() id!: string;
  @ApiProperty() baselineKey!: string;
  @ApiProperty() runId!: string;
  @ApiProperty() nodeId!: string;
  @ApiProperty() reportArtifactId!: string;
  @ApiProperty() reportSha256!: string;
  @ApiProperty() imageArtifactId!: string;
  @ApiProperty() imageSha256!: string;
  @ApiProperty() profileHash!: string;
  @ApiProperty() referenceHash!: string;
  @ApiProperty() submittedBy!: string;
  @ApiProperty() submittedAt!: string;
}
export class DesignVersionResponse extends DesignCandidateResponse {
  @ApiProperty() revision!: number;
  @ApiProperty() approvedBy!: string;
  @ApiProperty() approvedAt!: string;
  @ApiProperty() reason!: string;
}
export class DesignBaselineHistory {
  @ApiProperty({type:[DesignVersionResponse]}) versions!: DesignVersionResponse[];
  @ApiProperty({type:[DesignCandidateResponse]}) pending!: DesignCandidateResponse[];
}
