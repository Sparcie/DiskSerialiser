# DiskSerialiser

This is a tool for MS-DOS for helping to create disk images in situations
where the hard disk cannot be read by a modern machine. As long as the drive
works on the original machine you'll be able to send a image (img file) over
the serial port to another machine. The tool will support raw dumps, hex dumps
and using either X or Y modem.

Why would you want to do this? If you want to image a disk that you can't 
otherwise connect to a modern system for imaging. I have a few such disks.
- an IDE drive that doesn't read in modern adapters.
- an compact flash that doesn't read in my card reader.
- A whole bunch of small capacity SCSI drives

Yes it will be incredibly slow. So if you have a better option on hand use that!
This is a last resort only!

## Compatibility 

The program will use the BIOS functions to read sectors from the hard disk,
using CHS addressing. This should support MFM/RLL, ESDI, IDE/PATA and SCSI 
as long as the drive is small enough (smaller than 8.5G)

The reason this should work is the BIOS will do translation from CHS 
addressing where necessary. I will need to do some testing to verify this, 
but in principle LBA addressing could be used (through BIOS extensions)

## Current State 

This is definitely a work in progress, at the time of writing I have not
started writing the main program. I've been working on the libraries needed to
make it possible.

## License  

I'm making this public domain.
