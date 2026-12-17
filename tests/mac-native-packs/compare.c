#include <stdint.h>
#include <stdlib.h>

double compare_rgba(const unsigned char* a, const unsigned char* b, intptr_t count, double* alpha) {
    int64_t area = 0, delta = 0, rgb = 0;
    for(intptr_t i=0;i<count*4;i+=4) {
        area += a[i+3] > b[i+3] ? a[i+3] : b[i+3];
        delta += abs(a[i+3]-b[i+3]);
        for (int k=0;k<3;++k) rgb += abs(a[i+k]-b[i+k]);
    }
    *alpha = area ? (double)delta / area : 0;
    return area ? (double)rgb / (3*area) : 0;
}
