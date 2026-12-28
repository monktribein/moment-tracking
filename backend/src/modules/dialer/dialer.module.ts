import { Module } from "@nestjs/common";
import { DialerService } from "./application/dialer.service";
import { DialerController } from "./presentation/dialer.controller";

@Module({
  controllers: [DialerController],
  providers: [DialerService],
  exports: [DialerService],
})
export class DialerModule {}
