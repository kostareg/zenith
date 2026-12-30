`timescale 1ns / 1ps

/**
 * @brief the memory bus between the processor and memories or devices
 *
 * The bus is 64 bits wide with one request outstanding. A request is held, unchanged,
 * until a cycle with valid and ready both high. Every request, read or write, is then
 * answered by one cycle of rsp.valid, at least one cycle later.
 */
package bus_pkg;
    typedef struct packed {
        logic        valid;
        logic        write;
        logic [63:0] addr;   // 8-byte aligned
        logic [63:0] wdata;
        logic [7:0]  strb;   // byte lanes accessed, for reads as well as writes
    } bus_req_t;

    typedef struct packed {
        logic        ready;
        logic        valid;
        logic [63:0] rdata;
    } bus_rsp_t;
endpackage
