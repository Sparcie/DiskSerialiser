{ This unit implements the Xmodem protocol for transferring data.
  It is for sending data.

 Xmodem is relatively simple and doesn't have too many features.
 After the connection is initiated data is transferred in 128 byte
packets with minimal overhead. The remote host responds to each
packet with eithe an ACK or NAK signal. On NAK the sender is expected
to resent the data packet.

Xmodem can only send files in multiples of 128 bytes. The last packet has
to be padded to the full 128 bytes - typically will nulls (0) or Ctrl-Z
for ASCII files.

When done an EOT signal is sent and the remote host replies with an ACK
to acknowledge the end of transmission.

This unit uses serial.pas - you'll need to open the COM port and set the speed

You should disable range checking when using this unit as the CRC calculations
will fail range checks. You should also have full boolean evaluation turned on
}

{$R-}
{$B+}

unit xmodem;

interface

type
   packet = array[1..128] of byte;

{ Wait for the receiver to send either C or NAK
  This indicates the type of CRC to do
  returns true if handshake successful (begin sending)
  false otherwise }
function initiate:boolean;

{ sends a packet of data to the remote host - retransmitting if necessary
  returns false on an error (timeout or cancel signal)  true if successful.}
function sendPacket(var p :  packet):boolean;

{ends the transmission part way through }
procedure cancel;

{ ends the transmission - sends EOT and waits for an ACK }
procedure endOfTransmission;

{crc calculation functions - in case you want to test them }
function crc16(var p : packet): word;
function crc8(var p : packet):byte;

implementation

uses serial;

const
   ack = $06; {acknowledge}
   nak = $15; {negative acknowledge }
   soh = $01; { start of header }
   eot = $04; { end of transmission }
   can = $18; { cancel }

var
   usecrc16 : boolean;
   block    : byte; {the block number for xmodem (this is cyclic but starts at 1)}

{caclulate 8 bit checksum - simple checksum}
function crc8(var p : packet):byte;
var
   total : word;
   i	 : byte;
begin
   total:=0;
   for i:= 1 to 128 do
      total := total + p[i];
   crc8 := lo(total); {just want the low 8 bits}
end;

{ calculate 16 bit CRC - bit more complex }
function crc16(var p : packet): word;
var
   result : word;
   i,c	  : word; { loop counters }
begin
   result := 0;
   for i:= 1 to 128 do
   begin
      result := result xor ( word(p[i]) shl 8 );
      for c:= 1 to 8 do
	 if (result and $8000) > 0 then
	    result := (result shl 1) xor $1021
	 else
	    result := result shl 1;
   end;
   crc16 := result;
end;


{ Wait for the receiver to send either C or NAK
  This indicates the type of CRC to do
  returns true if handshake successful (begin sending)
  false otherwise }
function initiate:boolean;
var
   timeout : word;
   r	   : byte;
begin
   { try to receive the byte that the remote host will send
   it will either be C or NAK. C indicates using 16bit CRC. }
   r:= 0;
   timeout := 10; {10 second timeout - recv byte waits 1 second per call if nothing comes in }
   initiate := true;
   
   while ((timeout>0) and (recvByte(r))) do
	  dec(timeout);

   {if timeout = 0 we haven't gotten any data! }
   if timeout = 0 then
   begin
      initiate := false;
      exit;
   end;

   {check r to see if we are good to go and which CRC to use }
   case r of
     ord('C') : usecrc16 := true;
     nak : usecrc16 := false;
     else { if it's something else we aren't talking to an Xmodem receiver }
	initiate:=false;
   end;
   block := 1;
end;

{ sends a packet of data to the remote host - retransmitting if necessary
  returns false on an error (timeout or cancel signal)  true if successful.
  the transmission is terminated if false }
function sendPacket(var p :  packet):boolean;
var
   crc	   : word;
   retry   : word;
   done	   : boolean;
   timeout : word;
   b	   : byte; {input byte from receiver}
   i	   : word; {loop counter}
   error   : boolean;
begin
   retry := 10;
   done := false;
   sendPacket := true;

   flushRecv;

   {get CRC }
   if usecrc16 then
      crc := crc16(p)
   else
      crc := crc8(p);

   { we will loop until the packet is confirmed to have arrived }
   while ((retry > 0) and not(done)) do
   begin
      dec(retry); { decrement retry count }
      error := false; { boolean to check for timeouts etc in sending data. }
      {send the header }
      error := sendByte(soh);
      error := error or sendByte(block);
      error := error or sendByte(not(block));
      {send the data}
      for i:= 1 to 128 do
	 error := error or sendByte(p[i]);
      {send the crc }
      if usecrc16 then
      begin
	 error := error or sendByte(hi(crc));
         error := error or sendByte(lo(crc))
      end
      else
	 error := error or sendByte(lo(crc));

      if (error) then
      begin
	 {we've had significant errors in sending data - either flow control or hardware has caused an issue }
	 retry := 0;
         sendPacket := false;
         error := sendByte(can); {cancel the transmission!}
         exit;
      end;

      {look for a response from the remote host  - should just be one byte
       3 second timeout}
      b:= 0;
      timeout := 3;
      while ((timeout>0) and recvByte(b)) do
	 dec(timeout);

      {writeln('response ',b, ' block ', block,' not block ',not(block));}

      {check the response}
      case b of
	ack : done:=true; {success!}
	can : retry := 0; {stop any further attempts}
      end;	
   end;
   { if we couldn't send the packet }
   if ((retry = 0) and not(done)) then
   begin
      sendPacket := false;
      error := sendByte(can); {cancel the transmission!}
      exit;
   end;
   {next block!}
   inc(block);
end;

{ends the transmission part way through }
procedure cancel;
var
   t : boolean;
begin
   t:= sendByte(can);
end;

{ ends the transmission - sends EOT and waits for an ACK }
procedure endOfTransmission;
var
   t	   : boolean;
   b	   : byte;
   timeout : word;
begin
   t:= sendByte(eot);
   { wait for a response }
   timeout := 10;
   while ((timeout>0) and recvByte(b)) do
      dec(timeout);
   {the response should be ack, but being EOT we don't care what the response is.}
end;


begin
   usecrc16 := false;
end.
