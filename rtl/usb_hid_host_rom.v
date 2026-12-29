// SPDX-License-Identifier: EUPL-1.2
// Programme de l'hôte USB ; même interface que le fichier d'origine de usb_hid_host.
`default_nettype none
module usb_hid_host_rom (input wire clk, input wire [13:0] adr, output reg [3:0] data);
    reg [3:0] mem [0:535];
    initial $readmemh("third_party/usb_hid_host/usb_hid_host_rom.hex", mem);
    always @(posedge clk) data <= mem[adr[9:0]];
endmodule
`default_nettype wire
