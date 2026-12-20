package vn.clgcom.qrkho;
import android.content.Context;
import android.graphics.*;
import android.graphics.pdf.PdfDocument;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.time.*;
import java.time.format.DateTimeFormatter;
import java.util.*;

final class Reports {
    private static final int BLUE=Color.rgb(15,92,180), NAVY=Color.rgb(14,35,67), MUTED=Color.rgb(69,84,104), LIGHT=Color.rgb(241,247,251);
    private static final DateTimeFormatter VN=DateTimeFormatter.ofPattern("dd/MM/yyyy HH:mm:ss",Locale.ROOT).withZone(ZoneId.of("Asia/Ho_Chi_Minh"));
    static String date(long epoch){return VN.format(Instant.ofEpochSecond(epoch));}
    static String cell(String value){
        String clean=value;
        if(!clean.isEmpty()&&"=+-@\t\r\n".indexOf(clean.charAt(0))>=0)clean="'"+clean;
        return "\"" + clean.replace("\"", "\"\"") + "\"";
    }
    static File create(Context c,String project,List<Store.Row> rows,String endpoint, boolean pdf)throws IOException{
        File dir=new File(new File(c.getCacheDir(),"reports"),UUID.randomUUID().toString());
        if(!dir.mkdirs())throw new IOException("Cannot create report folder");
        File out=new File(dir,pdf?"Bao-cao-thiet-bi-CLG.pdf":"Danh-sach-thiet-bi-CLG.csv");
        if(pdf)writePdf(out,project,rows,endpoint);else writeCsv(out,rows,endpoint);
        return out;
    }
    private static void writeCsv(File out,List<Store.Row> rows,String endpoint)throws IOException{
        try(Writer w=new BufferedWriter(new OutputStreamWriter(new FileOutputStream(out),StandardCharsets.UTF_8))){
            w.write("\uFEFFSTT,DuAn,MAC,Serial,GioQuetUTC,TrangThai\r\n");
            int i=0;
            for(Store.Row r:rows){
                String[] values={Integer.toString(++i),r.project,r.mac,r.serial,r.time(),r.state(endpoint)};
                List<String> line=new ArrayList<>();
                for(String v:values)line.add(cell(v));
                w.write(String.join(",",line));w.write("\r\n");
            }
        }
    }
    private static void writePdf(File out,String project,List<Store.Row> rows,String endpoint)throws IOException{
        final int w=595,h=842,n=24;
        int pages=Math.max(1,(rows.size()+n-1)/n);
        long sent=0,conflict=0,pending=0,local=0;
        for(Store.Row row:rows){
            switch(row.state(endpoint)){
                case "Đã gửi":sent++;break;
                case "Trùng trên Sheet":conflict++;break;
                case "Chờ gửi":pending++;break;
                default:local++;
            }
        }
        PdfDocument doc=new PdfDocument();
        try{
            Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
            for(int page=0;page<pages;page++){
                PdfDocument.Page dest=doc.startPage(new PdfDocument.PageInfo.Builder(w,h,page+1).create());
                Canvas canvas=dest.getCanvas();
                box(canvas,paint,0,0,w,115,NAVY);
                txt(canvas,paint,"CLG QR KHO",34,39,13,Color.WHITE,true,520);
                txt(canvas,paint,"Báo cáo thiết bị theo dự án",34,70,22,Color.WHITE,true,520);
                txt(canvas,paint,project,34,96,15,Color.WHITE,false,520);
                txt(canvas,paint,"Lập lúc: "+date(Instant.now().getEpochSecond())+" (UTC+7)",34,143,11,MUTED,false,520);
                String[] titles={"Thiết bị","Đã gửi","Chờ gửi","Trùng trên Sheet","Chỉ lưu máy"};
                long[] numbers={rows.size(),sent,pending,conflict,local};
                for(int i=0;i<5;i++){
                    int x=34+i*106;
                    box(canvas,paint,x,153,x+101,197,LIGHT);
                    txt(canvas,paint,titles[i],x+6,170,9,MUTED,false,90);
                    txt(canvas,paint,Long.toString(numbers[i]),x+6,189,14,NAVY,true,90);
                }
                String[] head={"STT","MAC","S/N","Giờ quét (UTC+7)","Trạng thái"};
                int[] offsets={39,76,193,325,450}, widths={32,110,125,117,106};
                box(canvas,paint,34,215,561,239,BLUE);
                for(int i=0;i<head.length;i++)txt(canvas,paint,head[i],offsets[i],231,10,Color.WHITE,true,widths[i]);
                for(int i=page*n;i<Math.min(rows.size(),(page+1)*n);i++){
                    Store.Row row=rows.get(i);int y=240+(i-page*n)*22;
                    if(i%2==0)box(canvas,paint,34,y,561,y+22,LIGHT);
                    String[] line={Integer.toString(i+1),row.mac,row.serial,date(row.epoch),row.state(endpoint)};
                    for(int j=0;j<line.length;j++)txt(canvas,paint,line[j],offsets[j],y+15,9,NAVY,false,widths[j]);
                }
                txt(canvas,paint,"Dữ liệu trên Android hiện tại • Không gồm PWD",34,812,9,MUTED,false,430);
                txt(canvas,paint,"Trang "+(page+1)+"/"+pages,482,812,9,MUTED,true,75);
                doc.finishPage(dest);
            }
            try(OutputStream wfile=new FileOutputStream(out)){doc.writeTo(wfile);}
        } finally {doc.close();}
    }
    private static void box(Canvas c,Paint p,float left,float top,float right,float bottom,int color){
        p.setColor(color);c.drawRect(left,top,right,bottom,p);
    }
    private static void txt(Canvas c,Paint p,String value,int x,int y,int size,int color,boolean bold,int width){
        p.setColor(color);p.setTextSize(size);p.setTypeface(bold?Typeface.DEFAULT_BOLD:Typeface.DEFAULT);
        if(p.measureText(value)>width){
            int max=p.breakText(value,true,width-p.measureText("…"),null);
            value=value.substring(0,Math.max(0,max))+"…";
        }
        c.drawText(value,x,y,p);
    }
}
