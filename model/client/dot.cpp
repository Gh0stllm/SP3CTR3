#include <cstdint>
// Portable fallback for x86-64 and ARM. Accumulate signed products exactly.
extern "C" void dot16(int rows,int n,const int8_t* w,const int16_t* x,int64_t* out){
 for(int i=0;i<rows;i++,w+=n){
  int64_t total=0;
  for(int j=0;j<n;j++)total+=static_cast<int64_t>(w[j])*x[j];
  out[i]=total;
 }
}
