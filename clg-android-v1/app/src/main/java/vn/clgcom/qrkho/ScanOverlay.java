package vn.clgcom.qrkho;
import android.content.Context;
import android.graphics.*;
import android.view.View;

final class ScanOverlay extends View{
    private final Paint p=new Paint(Paint.ANTI_ALIAS_FLAG);
    private final boolean batch;
    ScanOverlay(Context c,boolean batch){super(c);this.batch=batch;setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);}
    @Override protected void onDraw(Canvas canvas){
        float width=getWidth(),height=getHeight();
        float x=width*.07f, y=batch?height*.10f:height*.40f;
        p.setColor(Color.argb(100,0,0,0));
        canvas.drawRect(0,0,width,y,p);canvas.drawRect(0,height-y,width,height,p);
        canvas.drawRect(0,y,x,height-y,p);canvas.drawRect(width-x,y,width,height-y,p);
        p.setColor(Color.rgb(255,198,40)); p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(3*getResources().getDisplayMetrics().density);
        canvas.drawRoundRect(x,y,width-x,height-y,15,15,p);p.setStyle(Paint.Style.FILL);
    }
}
